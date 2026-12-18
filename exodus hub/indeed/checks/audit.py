"""Structural Luau audit: discover modules, follow dependency aliases, validate API use."""
from dataclasses import dataclass, field
from pathlib import Path
import json
import re
from minify import ast, walk, position
from manifests import common, hub_entries, hub_profiles, source_for, ROOT


def local_key(node):
    if node and node.get('type') == 'AstExprLocal': node = node['local']
    return (node['location'], node['name']) if node and node.get('type') == 'AstLocal' else None


def literal(node):
    if not node: return None
    kind = node.get('type')
    if kind.startswith('AstExprConstant'): return node.get('value')
    if kind == 'AstExprTable':
        items = node.get('items', [])
        if items and all(item['kind'] == 'item' for item in items): return [literal(item['value']) for item in items]
        return {literal(item['key']): literal(item['value']) for item in items if item['kind'] != 'item'}
    return None


@dataclass
class Model:
    name: str
    path: str
    source: str
    tree: dict
    contract: dict = field(default_factory=dict)
    owner: tuple | None = None
    functions: dict = field(default_factory=dict)
    assignments: list = field(default_factory=list)
    nodes: list = field(default_factory=list)
    functions_by_local: dict = field(default_factory=dict)
    values: dict = field(default_factory=dict)
    objects: dict = field(default_factory=dict)
    returns: dict = field(default_factory=dict)

    def error(self, node, message):
        line, column, *_ = position(node.get('location', '0,0 - 0,0'))
        return f'{self.path}:{line+1}:{column+1}: {self.name}: {message}'


def load_model(name, path):
    source = source_for(name, path)
    model = Model(name, path, source, ast(source))
    model.nodes = list(walk(model.tree))
    for node in model.nodes:
        kind = node.get('type')
        if kind == 'AstStatAssign':
            for var, value in zip(node['vars'], node['values']):
                if var.get('type') == 'AstExprIndexName' and var['index'] == '__contract':
                    model.contract = literal(value) or {}
                    model.owner = local_key(var['expr'])
        if kind == 'AstStatLocal':
            model.assignments.append((node['vars'], node['values']))
        elif kind == 'AstStatAssign':
            model.assignments.append((node['vars'], node['values']))
    for node in model.nodes:
        if node.get('type') == 'AstStatFunction':
            target, func = node['name'], node['func']
            if target.get('type') == 'AstExprIndexName' and local_key(target['expr']) == model.owner:
                model.functions[target['index']] = func
        elif node.get('type') == 'AstStatLocalFunction':
            key = local_key(node.get('name'))
            if key: model.functions_by_local[key] = node['func']
    # Exports frequently point to a local implementation instead of declaring
    # `function API.method`. Resolve those aliases before forwarding calls.
    for _ in range(len(model.assignments) + 1):
        changed = False
        for targets, values in model.assignments:
            for target, value in zip(targets, values):
                func = value if value.get('type') == 'AstExprFunction' else model.functions_by_local.get(local_key(value))
                if not func: continue
                key = local_key(target)
                if key and key not in model.functions_by_local:
                    model.functions_by_local[key] = func; changed = True
                elif target.get('type') == 'AstExprIndexName' and local_key(target['expr']) == model.owner:
                    model.functions[target['index']] = func
        if not changed: break
    return model


KNOWN_MODULES = set()

def audit_models(models):
    errors = set()
    # Expressions use compact immutable origins. Passing a dependency into a
    # factory keeps the original consumer's declared view and its permission.
    def module(provider, owner, alias): return ('module', provider, owner, alias)
    for m in models.values():
        if not m.contract: errors.add(m.error(m.tree, 'missing literal __contract'))
        requires = m.contract.get('requires', {})
        for alias, provider_name in requires.items():
            if provider_name not in models: errors.add(m.error(m.tree, f'unknown dependency {alias}: {provider_name}'))
        for category, exports in [('requiresMethods', 'provides'), ('requiresData', 'data')]:
            for alias, members in m.contract.get(category, {}).items():
                if alias not in requires: errors.add(m.error(m.tree, f'{category} has no dependency: {alias}')); continue
                provider = models.get(requires[alias])
                if provider:
                    for member in members:
                        if member not in provider.contract.get(exports, {}): errors.add(m.error(m.tree, f'missing declared API {requires[alias]}.{member}'))
        if m.owner: m.values[m.owner] = {module(m.name, m.name, '$self')}
        for key, func in m.functions_by_local.items():
            m.values.setdefault(key, set()).add(('function', m.name, func['location']))
        setup = m.functions.get('setup')
        if setup and setup.get('args'): m.values[local_key(setup['args'][0])] = {('deps', m.name)}
        for func in (node for node in m.nodes if node.get('type') == 'AstExprFunction'):
            # Composition APIs receive a discovered module registry, not game-
            # specific module names in the validator.
            for argument in func.get('args', []):
                key = local_key(argument)
                fields = set()
                for n in walk(func['body']):
                    parent = n.get('expr', {})
                    if n.get('type') == 'AstExprIndexName' and parent.get('type') == 'AstExprIndexName' and local_key(parent['expr']) == key:
                        provider = models.get(parent['index'])
                        if provider and n['index'] in set(provider.contract.get('provides', {})) | set(provider.contract.get('data', {})):
                            fields.add(parent['index'])
                if len(fields) >= 2 and not m.values.get(key): m.values[key] = {('registry',)}
    functions = {(m.name, func['location']): (m, func) for m in models.values() for func in m.nodes if func.get('type') == 'AstExprFunction'}
    def statements(node):
        if not isinstance(node, (dict, list)): return
        if isinstance(node, list):
            for item in node: yield from statements(item)
        elif node.get('type') != 'AstExprFunction':
            if node.get('type') == 'AstStatReturn': yield node
            for value in node.values(): yield from statements(value)
    returns_by_model = {m.name: [] for m in models.values()}
    for owner, func in functions.values():
        returns = tuple(node['list'][0] for node in statements(func['body']) if node.get('list'))
        returns_by_model[owner.name].append((func['location'], returns))
    def expression(m, node, depth=0):
        if not node or depth > 16: return set()
        kind = node.get('type')
        if kind == 'AstExprLocal': return m.values.get(local_key(node), set())
        if kind in ('AstExprGroup', 'AstExprTypeAssertion'): return expression(m, node['expr'], depth+1)
        if kind == 'AstExprTable':
            key = node['location']
            fields = m.objects.setdefault(key, {})
            for item in node.get('items', []):
                field = literal(item.get('key'))
                if isinstance(field, str): fields.setdefault(field, set()).update(expression(m, item['value'], depth+1))
            return {('object', m.name, key)}
        if kind == 'AstExprFunction': return {('function', m.name, node['location'])}
        if kind in ('AstExprIndexName', 'AstExprIndexExpr'):
            field = node.get('index') if kind == 'AstExprIndexName' else literal(node.get('index'))
            if not isinstance(field, str):
                for origin in expression(m, node['expr'], depth+1):
                    if origin[0] == 'module' and not origin[3].startswith('$'):
                        errors.add(m.error(node, f'unresolved dynamic API member: {origin[1]} (view {origin[2]}.{origin[3]})'))
                return set()
            result = set()
            for origin in expression(m, node['expr'], depth+1):
                if origin[0] == 'deps':
                    consumer = models[origin[1]]
                    requires = consumer.contract.get('requires', {})
                    if field in requires: result.add(module(requires[field], consumer.name, field))
                    elif field not in consumer.contract.get('inputs', {}): errors.add(m.error(node, f'undeclared injected dependency {field}'))
                elif origin[0] == 'registry':
                    if field in models: result.add(module(field, m.name, '$registry'))
                    elif field not in KNOWN_MODULES: errors.add(m.error(node, f'unknown registry module {field}'))
                elif origin[0] == 'module': result.add(('member', *origin[1:], field))
                elif origin[0] == 'object': result.update(models[origin[1]].objects.get(origin[2], {}).get(field, set()))
            return result
        if kind == 'AstExprCall':
            result = set()
            for target in targets(m, node):
                result.update(models[target[0]].returns.get(target[1], set()))
            return result
        if kind == 'AstExprBinary':
            if node['op'] == 'And': return expression(m, node['right'], depth+1)
            if node['op'] == 'Or': return expression(m, node['left'], depth+1) | expression(m, node['right'], depth+1)
            return set()
        if kind == 'AstExprIfElse': return expression(m, node['trueExpr'], depth+1) | expression(m, node['falseExpr'], depth+1)
        return set()
    def targets(m, call):
        result = set()
        for origin in expression(m, call['func'], 1):
            if origin[0] == 'function': result.add((origin[1], origin[2]))
            elif origin[0] == 'member' and origin[1] in models:
                provider = models[origin[1]]
                func = provider.functions.get(origin[-1])
                if func: result.add((provider.name, func['location']))
        return result
    def update(m, target, origins):
        if not origins: return False
        key = local_key(target)
        if key:
            before = len(m.values.get(key, ()))
            m.values.setdefault(key, set()).update(origins)
            return len(m.values[key]) != before
        if target.get('type') == 'AstExprIndexName':
            changed = False
            for origin in expression(m, target['expr']):
                if origin[0] == 'object':
                    fields = models[origin[1]].objects.setdefault(origin[2], {})
                    value = fields.setdefault(target['index'], set())
                    before = len(value); value.update(origins); changed |= len(value) != before
            return changed
        return False
    def cardinality():
        return sum(sum(len(value) for value in m.values.values())
                   + sum(len(value) for fields in m.objects.values() for value in fields.values())
                   + sum(len(value) for value in m.returns.values()) for m in models.values())
    for iteration in range(100):
        before_pass = cardinality()
        changed = False
        for m in models.values():
            for left, right in m.assignments:
                for target, value in zip(left, right): changed |= update(m, target, expression(m, value))
            for node in m.nodes:
                if node.get('type') == 'AstExprCall':
                    for key in targets(m, node):
                        owner, func = functions[key]
                        for argument, value in zip(func.get('args', []), node.get('args', [])):
                            changed |= update(owner, argument, expression(m, value))
            for location, returns in returns_by_model[m.name]:
                result = m.returns.setdefault(location, set())
                before = len(result)
                for value in returns: result.update(expression(m, value))
                changed |= len(result) != before
        if not changed and cardinality() == before_pass: break
    else:
        errors.add('Internal API analysis did not converge; no clean result can be issued')
    for m in models.values():
        provides = set(m.contract.get('provides', {}))
        data = set(m.contract.get('data', {}))
        for name in m.functions:
            if name not in provides: errors.add(m.error(m.functions[name], f'public function {name} missing from provides'))
        for node in m.nodes:
            if node.get('type') == 'AstExprCall':
                for origin in expression(m, node['func']):
                    if origin[0] == 'member' and origin[1] in models and origin[-1] in models[origin[1]].contract.get('data', {}):
                        errors.add(m.error(node, f'data is not callable: {origin[1]}.{origin[-1]}'))
            if node.get('type') not in ('AstExprIndexName', 'AstExprIndexExpr'): continue
            for origin in expression(m, node):
                if origin[0] != 'member': continue
                _, provider_name, consumer_name, alias, member = origin
                if provider_name not in models:
                    errors.add(m.error(node, f'unknown provider {provider_name}')); continue
                provider = models[provider_name]
                methods, fields = set(provider.contract.get('provides', {})), set(provider.contract.get('data', {}))
                if member in ('__contract', '__config'): continue
                if member not in methods | fields:
                    errors.add(m.error(node, f'API does not exist: {provider_name}.{member}')); continue
                if alias.startswith('$'): continue
                owner = models[consumer_name]
                declared = owner.contract.get('requiresMethods' if member in methods else 'requiresData', {}).get(alias, {})
                if member not in declared: errors.add(m.error(node, f'undeclared API {provider_name}.{member} (view {consumer_name}.{alias})'))
    return sorted(errors)


def profiles():
    shared = common()
    return [('universal', shared)] + [(ident, shared + hub_entries(profile)) for ident, profile in hub_profiles().items()]


def audit():
    global KNOWN_MODULES
    KNOWN_MODULES = {name for _, entries in profiles() for name, _ in entries}
    errors = set()
    for ident, entries in profiles():
        models = {}
        for name, path in entries:
            # Fresh data-flow state per integration, parsed source shared.
            try:
                models[name] = load_model(name, path)
            except (OSError, ValueError) as error:
                errors.add(f'{path}: cannot audit {name}: {error}')
        errors.update(audit_models(models))
    return sorted(errors)

if __name__ == '__main__':
    findings = audit()
    print('\n'.join(findings) if findings else 'Internal API data-flow audit OK')
    raise SystemExit(bool(findings))
