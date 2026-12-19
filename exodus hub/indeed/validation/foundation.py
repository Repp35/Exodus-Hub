# [[ foundation ]]

# imports
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import json
import os
import shutil
import subprocess

# state
GROUPS = ("SINTAXE", "GLOBAL ROBLOX", "GLOBAL EXECUTOR", "API INTERNA",
          "CONFIG/UI", "FRONTEIRA UI", "FIAÇÃO", "GERADOS", "STARTUP")

# code
class Report:
    def __init__(self):
        self.errors = {group: [] for group in GROUPS}
        self.warnings = {group: [] for group in GROUPS}
    def error(self, group, message):
        self.errors[group].append(message)
    def warn(self, group, message):
        self.warnings[group].append(message)
    def total_errors(self):
        return sum(len(items) for items in self.errors.values())

# helpers
def find_tool(env_var, name):
    candidate = os.environ.get(env_var)
    if candidate:
        return candidate if Path(candidate).exists() or shutil.which(candidate) else None
    luau_bin = os.environ.get("LUAU_BIN")
    if luau_bin:
        sibling = Path(luau_bin).parent / name
        if sibling.exists():
            return str(sibling)
    return shutil.which(name)
def load_allowlist(checks_dir, filename):
    path = checks_dir / filename
    if not path.exists():
        return set()
    return {line.strip() for line in path.read_text().splitlines()
            if line.strip() and not line.strip().startswith("#")}
def line_of(node):
    location = (node or {}).get("location", "0,0")
    return int(location.split(",")[0]) + 1
def walk(node, func_depth=0):
    if isinstance(node, dict):
        yield node, func_depth
        inner = func_depth + (1 if node.get("type") == "AstExprFunction" else 0)
        for value in node.values():
            yield from walk(value, inner)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value, func_depth)
def table_fields(node):
    fields = {}
    for item in node.get("items", []):
        key = (item.get("key") or {}).get("value")
        if isinstance(key, str):
            fields[key] = item["value"]
    return fields
def const(node, kind=None):
    if node and node.get("type", "").startswith("AstExprConstant"):
        if kind is None or node["type"] == kind:
            return node.get("value")
    return None
def number_value(node):
    value = const(node, "AstExprConstantNumber")
    if value is not None:
        return value
    if node and node.get("type") == "AstExprUnary" and node.get("op") == "Minus":
        inner = number_value(node["expr"])
        return -inner if inner is not None else None
    return None
def chain_root(node):
    fields = []
    while node and node.get("type") == "AstExprIndexName":
        fields.append(node["index"])
        node = node["expr"]
    return node, list(reversed(fields))
def root_name(node):
    if not node:
        return None
    if node.get("type") == "AstExprGlobal":
        return node["global"]
    if node.get("type") == "AstExprLocal":
        return node["local"]["name"]
    return None
def game_scopes(modules):
    prefixes = []
    for module_id in modules:
        parts = module_id.split("/")
        if parts[0] != "games":
            continue
        if len(parts) == 2:
            prefixes.append(module_id)
        elif parts[-1] == "pages":
            prefixes.append("/".join(parts[:-1]))
    return sorted(prefixes, key=len, reverse=True)
def scope_of(module_id, prefixes):
    if module_id == "universal" or module_id.startswith("universal/"):
        return "universal"
    if not module_id.startswith("games/"):
        return "shared"
    for prefix in prefixes:
        if module_id == prefix or module_id.startswith(prefix + "/"):
            return prefix
    parts = module_id.split("/")
    if len(parts) >= 3 and parts[2] == "shared":
        return "/".join(parts[:3])
    return "/".join(parts[:2])
def scopes_conflict(a, b):
    if a == b or "shared" in (a, b) or "universal" in (a, b):
        return True
    for shared, other in ((a, b), (b, a)):
        if shared.endswith("/shared") and other.startswith(shared[:-len("shared")]):
            return True
    return False

# code
class FileFacts:
    def __init__(self, module_id, relative, tree):
        self.module_id = module_id
        self.relative = relative
        self.tree = tree
        self.nodes = list(walk(tree)) if tree else []

# helpers
def check_syntax(report, root, modules, compile_bin, ast_bin, require_tools):
    if compile_bin:
        paths = [str(path) for path in modules.values()]
        result = subprocess.run([compile_bin, "--null", *paths],
                                capture_output=True, text=True)
        for line in result.stderr.splitlines():
            line = line.strip()
            if not line:
                continue
            for module_id, path in modules.items():
                if line.startswith(str(path)):
                    line = path.relative_to(root).as_posix() + line[len(str(path)):]
                    break
            report.error("SINTAXE", line)
    elif require_tools:
        report.error("SINTAXE", "luau-compile not found (LUAU_COMPILE_BIN or PATH); "
                                "--require-tools makes this fatal")
    else:
        report.warn("SINTAXE", "luau-compile not found; syntax check skipped")
    if not ast_bin:
        message = ("luau-ast not found (LUAU_AST_BIN or PATH); AST-based groups "
                   "(globals, API, config, UI boundary, generated) cannot run")
        if require_tools:
            report.error("SINTAXE", message + "; --require-tools makes this fatal")
        else:
            report.warn("SINTAXE", message)
def parse_asts(report, root, modules, ast_bin):
    if not ast_bin:
        return {}
    def parse(item):
        module_id, path = item
        result = subprocess.run([ast_bin, str(path)], capture_output=True, text=True)
        if result.returncode:
            return module_id, None, (result.stderr or result.stdout).strip()
        return module_id, json.loads(result.stdout)["root"], None
    facts = {}
    with ThreadPoolExecutor(max_workers=min(8, (os.cpu_count() or 4))) as pool:
        for module_id, tree, failure in pool.map(parse, modules.items()):
            relative = modules[module_id].relative_to(root).as_posix()
            if failure:
                if not any(relative in item for item in report.errors["SINTAXE"]):
                    first = failure.splitlines()[0] if failure else "parse failed"
                    report.error("SINTAXE", f"{relative}: {first}")
            facts[module_id] = FileFacts(module_id, relative, tree)
    return facts
