"""Discover hub folders and generate the loader's immutable game catalog."""
from pathlib import Path
import argparse
import json
import re
import hashlib
import math
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_AUTHOR = 'deltapolinha_2915'

def shared(root=ROOT):
    entries, seen = [], set()
    for folder in ('core', 'ui', 'universal'):
        for path in sorted((root / folder).rglob('*.luau')):
            if path.name == 'catalog.luau': continue
            source = path.read_text()
            marker = re.search(r'^-- @modules ([\w, ]+)$', source, re.M)
            if not marker: raise ValueError(f'{path}: @modules declaration required')
            for name in marker[1].replace(' ', '').split(','):
                if not name or name in seen: raise ValueError(f'{path}: duplicate module {name}')
                seen.add(name)
                entries.append({'name': name, 'path': path.relative_to(root).as_posix(), 'hash': hashlib.sha256(path.read_bytes()).hexdigest()})
    return entries

def discover(root=ROOT):
    profiles, ids, places, universes = [], set(), set(), set()
    reserved = {entry["name"] for entry in shared(root)}
    hubs = root / 'hubs'
    for info in sorted(hubs.rglob('hub.json')):
        folders = info.parent.relative_to(hubs).parts
        if len(folders) not in (1, 2):
            raise ValueError(f'{info}: use hubs/<game> or hubs/<category>/<game>')
        category = folders[0] if len(folders) == 2 else None
        if category and not re.fullmatch(r'[a-z0-9]+(?:-[a-z0-9]+)*', category):
            raise ValueError(f'{info}: invalid category folder')
        if category and (hubs / category / 'hub.json').exists():
            raise ValueError(f'{info}: category cannot also be a game')
        profile = json.loads(info.read_text())
        forbidden = {'permissions', 'checkPermissions', 'permissionPolicy', 'dataFolder', 'category'} & profile.keys()
        if forbidden: raise ValueError(f'{info}: host-owned fields: {sorted(forbidden)}')
        ident = profile.get('id', info.parent.name)
        if ident != info.parent.name or not re.fullmatch(r'[a-z0-9-]+', ident) or ident == 'universal' or ident in ids:
            raise ValueError(f'{info}: invalid or duplicate ID')
        ids.add(ident)
        if not isinstance(profile.get('title'), str) or not profile['title'].strip():
            raise ValueError(f'{info}: title required')
        for field in ['author', 'notification', 'version']:
            if field in profile and (not isinstance(profile[field], str) or not profile[field].strip()):
                raise ValueError(f'{info}: {field} must be a nonempty string')
        for field, used in [('placeIds', places), ('universeIds', universes)]:
            values = profile.get(field, [])
            if not isinstance(values, list) or any(type(value) is not int or value <= 0 or value in used for value in values) or len(set(values)) != len(values):
                raise ValueError(f'{info}: invalid or duplicate {field}')
            used.update(values)
        if not profile.get('placeIds') and not profile.get('universeIds'):
            fingerprint = profile.get('fingerprint')
            required = fingerprint.get('all') if isinstance(fingerprint, dict) else None
            if not isinstance(required, list) or len(required) < 3:
                raise ValueError(f'{info}: a game ID or fingerprint with at least three required probes is required')
        defaults = profile.get('defaults', {})
        if not isinstance(defaults, dict) or any(not re.fullmatch(r'[A-Za-z_]\w*', key) or type(value) not in (int, float, bool, str) or isinstance(value, float) and not math.isfinite(value) for key, value in defaults.items()):
            raise ValueError(f'{info}: invalid defaults')
        modules, seen = [], set()
        for path in sorted(info.parent.rglob('*.luau')):
            if "indeed" in path.relative_to(root).parts: continue
            name = path.stem.replace("_", "")
            if not re.fullmatch(r'\w+', name) or name in seen or name in reserved:
                raise ValueError(f'{path}: duplicate, reserved or invalid module name')
            if '__contract' not in path.read_text():
                raise ValueError(f'{path}: module contract required')
            seen.add(name)
            modules.append({'name': name, 'path': path.relative_to(root).as_posix(), 'hash': hashlib.sha256(path.read_bytes()).hexdigest()})
        if category:
            profile['category'] = category
        profiles.append({**profile, 'id': ident, 'author': profile.get('author', DEFAULT_AUTHOR),
                         'notification': profile.get('notification', f"Exodus Hub · {profile['title']} carregado."), 'modules': modules})
    return profiles

def literal(value):
    if isinstance(value, str): return json.dumps(value, ensure_ascii=False)
    if isinstance(value, list): return '{ ' + ', '.join(literal(item) for item in value) + ' }'
    if isinstance(value, dict): return '{ ' + ', '.join(f'{key} = {literal(item)}' for key, item in value.items()) + ' }'
    if type(value) is bool: return "true" if value else "false"
    if type(value) in (int, float): return str(value)
    raise ValueError(f'Unsupported catalog value: {value!r}')

def render(profiles):
    return '-- [[ catalog ]]\n--!strict\n--!optimize 2\n\n-- generated\nreturn {\n' + ''.join('  ' + literal(profile) + ',\n' for profile in profiles) + '}\n'

def tokens(text):
    return [part for part in re.findall(r'--[^\n]*|"(?:\\.|[^"\\])*"|[^\s]', text) if (not part.startswith('--') or part.startswith('--!')) and part != ',']

def fingerprint(value):
    return hashlib.sha256(json.dumps(value, ensure_ascii=False, separators=(',', ':')).encode('utf-8')).hexdigest()

def scope_revisions(sources, profiles):
    common = {path: source for path, source in sources.items()
              if not path.startswith('hubs/') or path in ('hubs/access.luau', 'hubs/registry.luau')}
    routing = [{key: value for key, value in profile.items() if key in ('id', 'category', 'placeIds', 'universeIds', 'fingerprint')} for profile in profiles]
    games = {'universal': fingerprint({})}
    for profile in profiles:
        owned = {entry['path']: sources[entry['path']] for entry in profile['modules']}
        games[profile['id']] = fingerprint({'sources': owned, 'profile': profile})
    return {'shared': fingerprint({'sources': common, 'routing': routing}), 'games': games}

def data_literal(value):
    if isinstance(value, dict):
        return '{ ' + ', '.join(f'[{json.dumps(key, ensure_ascii=False)}] = {data_literal(item)}' for key, item in value.items()) + ' }'
    if isinstance(value, list):
        return '{ ' + ', '.join(data_literal(item) for item in value) + ' }'
    return literal(value)

def generate_data(check):
    # JSON data travels through the same verified module/package path as code.
    changed = []
    for path in sorted((ROOT / 'hubs').rglob('*.data.json')):
        if 'indeed' in path.relative_to(ROOT).parts:
            continue
        output = path.with_name(path.name.removesuffix('.data.json') + '.luau')
        payload = json.loads(path.read_text())
        expected = ('--!optimize 2\n-- Generated from ' + path.name + '.\n'
                    'local Data = {}\nData.value = ' + data_literal(payload) + '\n'
                    'function Data.setup() return true end\n'
                    'Data.__contract = { provides = { "setup" }, data = { "value" }, requires = {} }\nreturn Data\n')
        if check:
            if not output.exists() or tokens(output.read_text()) != tokens(expected):
                raise SystemExit(f'{output.name} is stale. Run build_hub_catalog.py.')
        elif not output.exists() or tokens(output.read_text()) != tokens(expected):
            output.write_text(expected)
            changed.append(output)
    if changed:
        subprocess.run([sys.executable, str(ROOT / 'indeed/formatter.py'), '--in-place', *map(str, changed)], check=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    generate_data(args.check)
    import sys
    sys.path.insert(0, str(ROOT / 'indeed/checks'))
    from ui_boundary import violations
    errors = violations()
    if errors: raise SystemExit('\n'.join(errors))
    profiles = discover()
    outputs = {ROOT / 'hubs/catalog.luau': render(profiles), ROOT / 'core/catalog.luau': render(shared())}
    for path, expected in outputs.items():
        if args.check:
            if not path.exists() or tokens(path.read_text()) != tokens(expected):
                raise SystemExit(f'{path.name} is stale. Run build_hub_catalog.py.')
        else:
            path.write_text(expected)
    # Package runtime sources together: startup fetches one immutable archive,
    # not a separate HTTP request for every module. Catalog text is canonical.
    sources = {}
    for folder in ('core', 'ui', 'universal', 'hubs'):
        for source in sorted((ROOT / folder).rglob('*.luau')):
            if 'indeed' in source.relative_to(ROOT).parts: continue
            sources[source.relative_to(ROOT).as_posix()] = outputs[source] if source in outputs else source.read_text()
    archive = ROOT / 'dist/runtime.json'
    # Embed the loader for runtime-only automatic updates. Fingerprint the entire
    # deterministic source map, including loader changes, without a Git API lookup.
    sources['loader.luau'] = (ROOT / 'loader.luau').read_text()
    # The Action ships one bundle. Only distribution text is renamed/minified;
    # authored sources and public API names remain readable and unchanged.
    from minify import minify
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=min(8, (os.cpu_count() or 4))) as pool:
        sources = dict(zip(sources, pool.map(minify, sources.values())))
    runtime_shared = [{**entry, 'hash': hashlib.sha256(sources[entry['path']].encode()).hexdigest()} for entry in shared()]
    runtime_profiles = [{**profile, 'modules': [{**entry, 'hash': hashlib.sha256(sources[entry['path']].encode()).hexdigest()} for entry in profile['modules']]} for profile in profiles]
    sources['core/catalog.luau'] = minify(render(runtime_shared))
    sources['hubs/catalog.luau'] = minify(render(runtime_profiles))
    payload = json.dumps(sources, ensure_ascii=False, separators=(',', ':'))
    revision = hashlib.sha256(payload.encode('utf-8')).hexdigest()
    scopes = scope_revisions(sources, runtime_profiles)
    expected = json.dumps({'version': 1, 'revision': revision, 'scopes': scopes, 'sources': sources}, ensure_ascii=False, separators=(',', ':')) + '\n'
    if args.check:
        if not archive.exists() or archive.read_text() != expected:
            raise SystemExit('Runtime package is stale. Run build_hub_catalog.py.')
    else:
        archive.parent.mkdir(parents=True, exist_ok=True)
        archive.write_text(expected)
    index = ROOT / 'dist/index.json'
    expected = json.dumps({'version': 1, 'revision': revision, 'scopes': scopes}, ensure_ascii=False, separators=(',', ':')) + '\n'
    if args.check:
        if not index.exists() or index.read_text() != expected:
            raise SystemExit('Runtime index is stale. Run build_hub_catalog.py.')
    else:
        index.write_text(expected)
    print('Hub catalog and runtime package OK')

if __name__ == '__main__': main()
