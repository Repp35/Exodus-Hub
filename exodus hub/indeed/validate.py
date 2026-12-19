"""Holistic validation of the whole hub in one command.

    python3 indeed/validate.py [--require-tools] [--skip-generated]

Grouped report, never stops at the first error; exit != 0 on any error
(warnings do not fail). Runs from any cwd: the hub root is derived from
this file's location (indeed/ sits directly under the root).

Groups:
  SINTAXE        luau-compile --null over every module in one batch
  GLOBAL ROBLOX  unknown bare global; GetService with an invalid name
  GLOBAL EXECUTOR bare executor global (must go through env.get)
  API INTERNA    import(id) exists; api.* stays inside the SPEC set
  CONFIG/UI      config keys unique, default matches kind, page ids
                 unique, parentKey/minis reference existing keys (or the
                 core-generated <id>MiniInvisible/<id>MiniMovable and
                 <scaleKey>Locked mini keys), locked/lockedChildren are
                 booleans with lockedChildren only under locked, a
                 page/section/component transition is only "top", and
                 joined `with` parts follow the ui/kit contract (host/
                 part kinds, 1-3 parts, no host-restriction fields on a
                 part, part keys unique and defaulted like components)
  FRONTEIRA UI   GUI/Drawing creation outside ui/; TweenService outside
                 ui/motion.luau
  FIAÇÃO         every api.*/declarations.* field the UI reads is
                 delivered by core/bootstrap in the place it is read
                 (the reload button was invisible: controls.onReload
                 delivered, api.onReload read); delivered-but-unread
                 declaration fields warn
  GERADOS        dist/runtime.json + dist/index.json match the sources
  STARTUP        every module returns a table, top-level import graph is
                 acyclic, game declarations are well-formed, place/
                 universe ids are not claimed by two games, and the real
                 loader actually boots: a generated harness runs
                 loader.luau under the luau binary with a stubbed
                 executor/Roblox environment, serving dist/index.json
                 and dist/runtime.json from disk (no network), through
                 fetch, profile selection, bootstrap, onLoad, window
                 creation and present -- the whole hub coming up as in
                 game, loader included, with only the Roblox/executor
                 environment stubbed (indeed/startup_harness.luau).
                 It also covers loader self-update: an old cached
                 loader hands off to the bundle loader exactly once,
                 and a missing/uncompilable bundle loader falls back
                 with a warning. Any code error on that path is a
                 STARTUP error. This exists because a loader bug
                 (table.concat on a nil import stack, evaluated eagerly
                 by assert) passed every static check and only failed
                 in game.

Allowlists are data in indeed/checks/ (roblox-globals.txt,
executor-globals.txt, roblox-services.txt), kept separate so origin is
never ambiguous. Luau tools come from LUAU_COMPILE_BIN / LUAU_AST_BIN
(or LUAU_BIN's directory) or PATH. Without them the AST-based groups
are reported as skipped warnings; with --require-tools their absence is
a hard error. That is the only degraded mode: CI always has the tools.

Deliberate exemptions, each because the SPEC itself puts the code
outside the module environment: loader.luau and core/env.luau may name
executor globals bare (loader runs in the executor; env is the bridge),
loader.luau may create its tiny error toast GUI, and core/services.luau
may name TweenService (it is the service directory motion reads from).
api.* is not checked inside ui/ or core/bootstrap.luau (bootstrap is
what builds api). Universal is a game like the others
(universal/init.luau, always present, id "universal") and is validated
by the same declaration rules; because it loads with every game, its
config scope conflicts with everything, like shared code
(core/ui/access). Config-key uniqueness is scoped: shared code and
universal conflict with everything, a game conflicts
with itself and with its category's shared/ folder, but two different
games may reuse a key since they never load together.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from layout import module_files  # noqa: E402
GROUPS = ("SINTAXE", "GLOBAL ROBLOX", "GLOBAL EXECUTOR", "API INTERNA",
          "CONFIG/UI", "FRONTEIRA UI", "FIAÇÃO", "GERADOS", "STARTUP")
API_FIELDS = {"config", "notify", "scope", "character", "scheduler",
              "services", "player", "env", "import", "ui", "log", "isActive"}
API_SUBFIELDS = {"config": {"get", "set", "observe", "has"},
                 "scheduler": {"every", "onRender", "onPhysics"},
                 "env": {"get", "has", "fn"}}
# SPEC kinds plus the field names the current UI definitions already use
# (checkbox = bool, textInput = string), which the SPEC says to carry over.
COMPONENT_KINDS = {"toggle", "checkbox", "slider", "scroll", "number",
                   "button", "dropdown", "selection", "keybind", "color",
                   "input", "textInput", "display", "label", "group", "click",
                   "warning", "readout", "custom", "segmented", "rate_selector",
                   "multiSelect", "tabs", "colorPicker", "paragraph", "alert",
                   "divider", "progressBar", "mini", "row"}
KEYED_KINDS = {"toggle", "checkbox", "slider", "scroll", "number",
               "dropdown", "selection", "keybind", "color", "colorPicker",
               "input", "textInput", "segmented", "rate_selector"}
# Joined-component contract, mirrored from ui/kit.luau
# (Kit.WITH_PART_KINDS / Kit.WITH_HOST_KINDS and its header comment).
WITH_PART_KINDS = {"color", "colorPicker", "toggle", "checkbox", "keybind",
                   "button", "click", "input", "textInput", "number"}
WITH_HOST_KINDS = {"row", "label", "group", "button", "click", "toggle",
                   "off_on", "checkbox", "keybind", "keybind_selector",
                   "slider", "scroll", "input", "textInput", "number",
                   "dropdown", "multiSelect", "segmented", "selection",
                   "tabs", "rate_selector", "color", "colorPicker"}
WITH_PART_FORBIDDEN = ("children", "with", "parentKey", "parentId",
                       "parentAction", "under", "sectionChild", "mobileOnly",
                       "desktopOnly",
                       "visibleWhen", "description")
WITH_SHORTCUT_PART_KINDS = {"toggle", "checkbox", "button", "click",
                            "keybind"}
GUI_CLASSES = {
    "ScreenGui", "BillboardGui", "SurfaceGui", "Frame", "CanvasGroup",
    "ScrollingFrame", "TextLabel", "TextButton", "TextBox", "ImageLabel",
    "ImageButton", "ViewportFrame", "VideoFrame", "Highlight",
}
EXECUTOR_EXEMPT = {"loader.luau", "core/env.luau"}
GUI_EXEMPT_PREFIX = ("ui/",)
DECLARATION_PREFIX = ("games/", "universal/")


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
    """Yield (node, func_depth); depth>0 means inside a function body."""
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
    """For a.b.c return (root_node, [a, b, c] fields from the root)."""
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
    """Declaration prefixes: 'games/mm2' -> scope, from init/single files."""
    prefixes = []
    for module_id in modules:
        parts = module_id.split("/")
        if parts[0] != "games":
            continue
        if len(parts) == 2:
            prefixes.append(module_id)
        elif parts[-1] == "init":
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
        return "/".join(parts[:3])  # games/<category>/shared
    return "/".join(parts[:2])


def scopes_conflict(a, b):
    if a == b or "shared" in (a, b) or "universal" in (a, b):
        return True
    # games/ball/shared is loaded by every ball game.
    for shared, other in ((a, b), (b, a)):
        if shared.endswith("/shared") and other.startswith(shared[:-len("shared")]):
            return True
    return False


class FileFacts:
    def __init__(self, module_id, relative, tree):
        self.module_id = module_id
        self.relative = relative
        self.tree = tree
        self.nodes = list(walk(tree)) if tree else []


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
                # luau-compile already reported it when available; keep the
                # parse error visible either way, deduplicated by file.
                if not any(relative in item for item in report.errors["SINTAXE"]):
                    first = failure.splitlines()[0] if failure else "parse failed"
                    report.error("SINTAXE", f"{relative}: {first}")
            facts[module_id] = FileFacts(module_id, relative, tree)
    return facts


def check_globals_and_boundary(report, facts, roblox, executor, services):
    for fact in facts.values():
        rel = fact.relative
        in_ui = rel.startswith(GUI_EXEMPT_PREFIX)
        seen_globals = set()
        for node, _depth in fact.nodes:
            kind = node.get("type")
            if kind == "AstExprGlobal":
                name = node["global"]
                if (name, line_of(node)) in seen_globals:
                    continue
                seen_globals.add((name, line_of(node)))
                if name in executor:
                    if rel not in EXECUTOR_EXEMPT:
                        report.error("GLOBAL EXECUTOR",
                                     f"{rel}:{line_of(node)}: bare executor global "
                                     f"'{name}'; use env.get(\"{name}\")")
                elif name not in roblox:
                    report.error("GLOBAL ROBLOX",
                                 f"{rel}:{line_of(node)}: unknown global '{name}'")
            elif kind == "AstExprIndexName" and node["index"] == "TweenService":
                if rel not in ("ui/motion.luau", "core/services.luau"):
                    report.error("FRONTEIRA UI",
                                 f"{rel}:{line_of(node)}: TweenService outside "
                                 "ui/motion.luau")
            elif kind == "AstExprCall":
                func = node.get("func") or {}
                if func.get("type") != "AstExprIndexName":
                    continue
                method = func["index"]
                args = node.get("args", [])
                first = const(args[0], "AstExprConstantString") if args else None
                if method == "GetService":
                    if first is None:
                        report.warn("GLOBAL ROBLOX",
                                    f"{rel}:{line_of(node)}: GetService with "
                                    "non-literal name, cannot verify")
                    elif first not in services:
                        report.error("GLOBAL ROBLOX",
                                     f"{rel}:{line_of(node)}: invalid service "
                                     f"'{first}' in GetService")
                    elif first == "TweenService" and rel not in (
                            "ui/motion.luau", "core/services.luau"):
                        report.error("FRONTEIRA UI",
                                     f"{rel}:{line_of(node)}: TweenService outside "
                                     "ui/motion.luau")
                elif method == "new":
                    owner = root_name(func.get("expr"))
                    if owner == "Instance" and not in_ui and rel != "loader.luau":
                        if first is None:
                            report.error("FRONTEIRA UI",
                                         f"{rel}:{line_of(node)}: dynamic Instance.new "
                                         "outside ui/; UI ownership cannot be proven")
                        elif first in GUI_CLASSES or first.startswith("UI"):
                            report.error("FRONTEIRA UI",
                                         f"{rel}:{line_of(node)}: Instance.new(\"{first}\") "
                                         "outside ui/")
                    elif owner == "Drawing" and not in_ui:
                        report.error("FRONTEIRA UI",
                                     f"{rel}:{line_of(node)}: Drawing.new outside ui/")


def check_api(report, facts, modules):
    top_level_imports = {}
    for fact in facts.values():
        rel = fact.relative
        check_api_fields = not rel.startswith("ui/") and rel != "core/bootstrap.luau"
        seen_api = set()
        imports = []
        # Only the hub api counts: a parameter named api, an upvalue
        # `local api` filled later, or a bare global api. A local api
        # initialized from something else (e.g. require(PlayerModule))
        # is a different table and is not checked.
        api_bindings = set()
        for node, _depth in fact.nodes:
            if node.get("type") == "AstExprFunction":
                for arg in node.get("args", []):
                    if arg.get("name") == "api":
                        api_bindings.add((arg["location"], "api"))
            elif node.get("type") == "AstStatLocal":
                values = node.get("values", [])
                # `local ready, api = pcall(...)` initializes api too:
                # a trailing call expands to fill every variable.
                expands = bool(values) and values[-1].get("type") in (
                    "AstExprCall", "AstExprVarargs")
                for index, var in enumerate(node["vars"]):
                    if var.get("name") == "api" and index >= len(values) and not expands:
                        api_bindings.add((var["location"], "api"))
        for node, depth in fact.nodes:
            if node.get("type") == "AstExprIndexName" and check_api_fields:
                root, fields = chain_root(node)
                is_hub_api = root_name(root) == "api" and (
                    root.get("type") == "AstExprGlobal"
                    or (root["local"]["location"], "api") in api_bindings)
                if is_hub_api and fields:
                    marker = (tuple(fields[:2]), line_of(node))
                    if marker not in seen_api:
                        seen_api.add(marker)
                        if fields[0] not in API_FIELDS:
                            report.error("API INTERNA",
                                         f"{rel}:{line_of(node)}: api.{fields[0]} is "
                                         "not in the SPEC api set")
                        elif len(fields) > 1 and fields[0] in API_SUBFIELDS \
                                and fields[1] not in API_SUBFIELDS[fields[0]]:
                            report.error("API INTERNA",
                                         f"{rel}:{line_of(node)}: api.{fields[0]}."
                                         f"{fields[1]} is not in the SPEC api set")
            if node.get("type") == "AstExprCall":
                func = node.get("func") or {}
                is_import = (func.get("type") == "AstExprGlobal"
                             and func.get("global") == "import")
                if not is_import and func.get("type") == "AstExprIndexName" \
                        and func["index"] == "import":
                    root, fields = chain_root(func)
                    is_import = root_name(root) == "api" and fields == ["import"]
                if is_import:
                    args = node.get("args", [])
                    target = const(args[0], "AstExprConstantString") if args else None
                    if target is None:
                        report.warn("API INTERNA",
                                    f"{rel}:{line_of(node)}: import with non-literal "
                                    "id, cannot verify")
                    elif target not in modules:
                        report.error("API INTERNA",
                                     f"{rel}:{line_of(node)}: import(\"{target}\") "
                                     "does not exist")
                    elif depth == 0:
                        imports.append(target)
        top_level_imports[fact.module_id] = imports
    return top_level_imports


def default_problem(kind, fields):
    """None if the component default fits its kind, else a message."""
    default = fields.get("default")
    if default is None:
        return None  # handled by the caller (defaults table may cover it)
    if kind in ("toggle", "checkbox"):
        if const(default, "AstExprConstantBool") is None:
            return f"{kind} default must be a boolean"
    elif kind in ("slider", "scroll", "number"):
        value = number_value(default)
        if value is None:
            return f"{kind} default must be a number"
        low, high = number_value(fields.get("min")), number_value(fields.get("max"))
        if low is not None and value < low:
            return f"{kind} default {value} is below min {low}"
        if high is not None and value > high:
            return f"{kind} default {value} is above max {high}"
    elif kind in ("dropdown", "selection"):
        value = const(default, "AstExprConstantString")
        if value is None:
            return f"{kind} default must be a string"
        options = fields.get("options") or fields.get("choices")
        if options and options.get("type") == "AstExprTable":
            allowed = []
            for item in options.get("items", []):
                option = item["value"]
                if option.get("type") == "AstExprTable":
                    option = table_fields(option).get("value")
                allowed.append(const(option, "AstExprConstantString"))
            if all(option is not None for option in allowed) and value not in allowed:
                return f"{kind} default '{value}' is not one of its options"
    elif kind == "keybind":
        # Config accepts a key name ("F") or an EnumItem default
        # (Enum.KeyCode.RightShift, as HubToggleKey declares).
        if const(default, "AstExprConstantString") is None:
            root, fields = chain_root(default)
            if not (root_name(root) == "Enum" and len(fields) == 2
                    and fields[0] in ("KeyCode", "UserInputType")):
                return "keybind default must be a string or an " \
                    "Enum.KeyCode/UserInputType item"
    elif kind in ("input", "textInput"):
        if const(default, "AstExprConstantString") is None:
            return f"{kind} default must be a string"
    elif kind in ("color", "colorPicker"):
        if default.get("type") == "AstExprTable":
            parts = [number_value(item["value"]) for item in default.get("items", [])]
            if len(parts) != 3 or any(part is None or not 0 <= part <= 255
                                      for part in parts):
                return "color default must be {r, g, b} with values 0-255"
        elif default.get("type") != "AstExprCall":
            return "color default must be {r, g, b} or a Color3 call"
    return None


def check_locked(report, fields, where):
    """locked/lockedChildren declarations: booleans, children need the lock."""
    for field in ("locked", "lockedChildren"):
        node = fields.get(field)
        if node is None or const(node, "AstExprConstantBool") is not None:
            continue
        if node.get("type", "").startswith("AstExprConstant"):
            report.error("CONFIG/UI", f"{where}: {field} must be a boolean")
        else:
            report.warn("CONFIG/UI",
                        f"{where}: {field} is not a literal, cannot verify")
    if "lockedChildren" in fields:
        locked = fields.get("locked")
        if locked is None or const(locked, "AstExprConstantBool") is False:
            report.error("CONFIG/UI",
                         f"{where}: lockedChildren needs locked = true")


def check_transition(report, fields, where):
    """The only declared transition is "top" (page enters from the top)."""
    node = fields.get("transition")
    if node is None:
        return
    value = const(node, "AstExprConstantString")
    if value is not None:
        if value != "top":
            report.error("CONFIG/UI",
                         f"{where}: transition '{value}' is not supported; "
                         "only \"top\"")
    elif node.get("type", "").startswith("AstExprConstant"):
        report.error("CONFIG/UI", f"{where}: transition must be \"top\"")
    else:
        report.warn("CONFIG/UI",
                    f"{where}: transition is not a literal, cannot verify")


def check_with(report, fields, where, scope, keys, components, part_nodes):
    """Joined `with` parts (ui/kit contract) on one component table.

    Keyed part kinds are also visited as standalone component tables by
    check_config, which registers their key, checks the default shape
    and requires a default (on the part or in defaults) exactly like a
    component; duplicate part keys on the page therefore surface as
    duplicate config keys. This adds what that flat walk cannot see:
    host/part kind compatibility, the 1-3 part limit, forbidden part
    fields, shortcutKey placement, part key equal to the host key (when
    the host kind is unkeyed and unregistered) or to a shortcutKey, and
    registration of unkeyed-kind part keys (button/click) so they get
    the same duplicate/default treatment.
    """
    node = fields.get("with")
    if node is None:
        return
    host_kind = const(fields.get("kind"), "AstExprConstantString")
    if host_kind is None:
        report.warn("CONFIG/UI",
                    f"{where}: `with` host kind is not a literal, "
                    "cannot verify it can host parts")
    elif host_kind not in WITH_HOST_KINDS:
        report.error("CONFIG/UI",
                     f"{where}: component kind '{host_kind}' cannot host "
                     "`with` parts")
    if node.get("type") != "AstExprTable":
        if node.get("type", "").startswith("AstExprConstant"):
            report.error("CONFIG/UI",
                         f"{where}: `with` must be a list of 1-3 parts")
        else:
            report.warn("CONFIG/UI",
                        f"{where}: `with` is not a literal list, "
                        "cannot verify its parts")
        return
    items = node.get("items", [])
    parts = [item["value"] for item in items if item.get("kind") == "item"]
    if len(parts) != len(items):
        report.error("CONFIG/UI",
                     f"{where}: `with` must be a plain list of parts")
    if not 1 <= len(parts) <= 3:
        report.error("CONFIG/UI",
                     f"{where}: `with` needs 1-3 parts, got {len(parts)}")
    host_key = const(fields.get("key"), "AstExprConstantString")
    host_shortcut = const(fields.get("shortcutKey"), "AstExprConstantString")
    for part in parts:
        part_where = f"{where.rsplit(':', 1)[0]}:{line_of(part)}"
        if part.get("type") != "AstExprTable":
            report.warn("CONFIG/UI",
                        f"{part_where}: `with` part is not a literal "
                        "table, cannot verify it")
            continue
        part_nodes.add(id(part))
        part_fields = table_fields(part)
        part_kind = const(part_fields.get("kind"), "AstExprConstantString")
        if part_kind is None:
            if "kind" in part_fields:
                report.warn("CONFIG/UI",
                            f"{part_where}: `with` part kind is not a "
                            "literal, cannot verify it")
            else:
                report.error("CONFIG/UI",
                             f"{part_where}: `with` part needs a kind")
        elif part_kind not in WITH_PART_KINDS:
            report.error("CONFIG/UI",
                         f"{part_where}: invalid joined `with` part kind "
                         f"'{part_kind}'")
        for field in WITH_PART_FORBIDDEN:
            if field in part_fields:
                report.error("CONFIG/UI",
                             f"{part_where}: `with` part cannot declare "
                             f"{field} (parts inherit the host's "
                             "restrictions)")
        if "shortcutKey" in part_fields and part_kind is not None \
                and part_kind not in WITH_SHORTCUT_PART_KINDS:
            report.error("CONFIG/UI",
                         f"{part_where}: shortcutKey is not allowed on a "
                         f"{part_kind} `with` part")
        part_key = const(part_fields.get("key"), "AstExprConstantString")
        if "key" in part_fields and part_key is None:
            report.warn("CONFIG/UI",
                        f"{part_where}: `with` part key is not a literal, "
                        "cannot verify it")
        if part_key is not None:
            part_shortcut = const(part_fields.get("shortcutKey"),
                                  "AstExprConstantString")
            if part_key in (host_shortcut, part_shortcut) or (
                    host_kind not in KEYED_KINDS and part_key == host_key):
                report.error("CONFIG/UI",
                             f"{part_where}: `with` part key '{part_key}' "
                             "duplicates the host key or a shortcutKey")
            if part_kind not in KEYED_KINDS:
                keys.append((part_key, scope, part_where,
                             "default" in part_fields, "component"))
                if "default" not in part_fields:
                    components.append((part_key, scope, part_where))


def check_config(report, facts, prefixes):
    keys = []        # (key, scope, where, has_default, origin)
    pages = []       # (page_id, scope, where)
    references = []  # (key, scope, where, what)
    component_ids = []  # (id, scope, where)
    hierarchy = []  # (key, under, scope, where) independent children
    components = []  # (key, scope, where) keyed components without default
    dynamic_default_scopes = set()
    with_part_nodes = set()  # part tables: not hosts, skip their `with`
    for fact in facts.values():
        rel = fact.relative
        scope = scope_of(fact.module_id, prefixes)
        declaration_file = rel.startswith(DECLARATION_PREFIX) or rel == "core/pages.luau"
        if declaration_file:
            for node, _depth in fact.nodes:
                if node.get("type") == "AstStatAssign":
                    # X.defaults = { ... } (universal feature modules)
                    for var, value in zip(node["vars"], node.get("values", [])):
                        if var.get("type") == "AstExprIndexName" \
                                and ((var.get("expr") or {}).get("local", {}).get("name") == "defaults"
                                     or (var.get("expr") or {}).get("index") == "defaults"):
                            keys.append((var["index"], scope,
                                         f"{rel}:{line_of(value)}", True, "defaults"))
                        if var.get("type") == "AstExprIndexName" \
                                and var["index"] == "defaults" \
                                and value.get("type") == "AstExprTable":
                            where = f"{rel}:{line_of(value)}"
                            for key in table_fields(value):
                                keys.append((key, scope, where, True, "defaults"))
                if node.get("type") == "AstStatAssign":
                    for var in node.get("vars", []):
                        expr = var.get("expr") or {}
                        if var.get("type") == "AstExprIndexExpr" and (
                                (expr.get("local") or {}).get("name") == "defaults"
                                or expr.get("index") == "defaults"):
                            dynamic_default_scopes.add(scope)
                if node.get("type") == "AstStatLocal":
                    for var, value in zip(node["vars"], node.get("values", [])):
                        if var.get("name") == "defaults" and value.get("type") == "AstExprTable":
                            where = f"{rel}:{line_of(value)}"
                            for key in table_fields(value):
                                keys.append((key, scope, where, True, "defaults"))
        for node, _depth in fact.nodes:
            if node.get("type") != "AstExprTable":
                continue
            fields = table_fields(node)
            where = f"{rel}:{line_of(node)}"
            kind = const(fields.get("kind"), "AstExprConstantString")
            if kind is not None and (kind in COMPONENT_KINDS or declaration_file):
                if kind not in COMPONENT_KINDS:
                    if "key" in fields or "title" in fields:
                        report.error("CONFIG/UI",
                                     f"{where}: unknown component kind '{kind}'")
                elif kind in KEYED_KINDS:
                    key = const(fields.get("key"), "AstExprConstantString")
                    if key is None and "key" in fields:
                        report.warn("CONFIG/UI",
                                    f"{where}: {kind} component key is not a "
                                    "literal, cannot verify")
                    elif key is None:
                        if "action" not in fields and "onChange" not in fields:
                            report.error("CONFIG/UI",
                                         f"{where}: {kind} component needs a key")
                    else:
                        problem = default_problem(kind, fields)
                        if problem:
                            report.error("CONFIG/UI", f"{where}: key '{key}': {problem}")
                        keys.append((key, scope, where, "default" in fields, "component"))
                        if "default" not in fields:
                            components.append((key, scope, where))
            if "id" in fields and ("sections" in fields or "components" in fields):
                page_id = const(fields["id"], "AstExprConstantString")
                if page_id is not None:
                    pages.append((page_id, scope, where))
            if declaration_file:
                # A defaults table provides defaults for component keys and
                # registers config keys without components; it is not a
                # second declaration of the same key.
                defaults = fields.get("defaults")
                if defaults and defaults.get("type") == "AstExprTable":
                    for key, _value in table_fields(defaults).items():
                        keys.append((key, scope, where, True, "defaults"))
                # A declaration's keys map ({ PanelWidth = "number", ... })
                # registers keys that intentionally have no default, the
                # same form core/config's schema honors.
                keys_map = fields.get("keys")
                if keys_map and keys_map.get("type") == "AstExprTable" and any(
                        sibling in fields for sibling in
                        ("pages", "sections", "defaults", "minis", "additions")):
                    for key, value in table_fields(keys_map).items():
                        if const(value, "AstExprConstantString") is not None:
                            keys.append((key, scope, where, True, "keys"))
                # locked/lockedChildren live on components (and minis,
                # sections, pages); transition on pages/sections/components.
                # lockedChildren is specific enough to check wherever it is
                # declared, so a misplaced one cannot slip through.
                page_like = "id" in fields and ("sections" in fields
                                                or "components" in fields)
                section_like = kind is None and "components" in fields
                if kind in COMPONENT_KINDS or page_like or section_like:
                    check_locked(report, fields, where)
                    check_transition(report, fields, where)
                elif "lockedChildren" in fields or ("locked" in fields
                                                    and "id" in fields):
                    check_locked(report, fields, where)
                if "with" in fields and id(node) not in with_part_nodes:
                    check_with(report, fields, where, scope, keys,
                               components, with_part_nodes)
                parent = const(fields.get("parentKey"), "AstExprConstantString")
                if parent is not None:
                    references.append((parent, scope, where, "parentKey"))
                # Section child: visual child of the section, always
                # active; mutually exclusive with parent*/under.
                if "sectionChild" in fields:
                    value = fields["sectionChild"]
                    if not (value.get("type") == "AstExprConstantBool"
                            and value.get("value") is True):
                        report.error("CONFIG/UI",
                                     f"{where}: sectionChild must be true")
                    elif any(field in fields for field in
                             ("parentKey", "parentId", "parentAction",
                              "under")):
                        report.error("CONFIG/UI",
                                     f"{where}: sectionChild and parent*/"
                                     "under are mutually exclusive")
                # Independent child: `under` is hierarchy only (always
                # visible/editable), mutually exclusive with parent*.
                if "under" in fields:
                    under = const(fields.get("under"), "AstExprConstantString")
                    if under is None or not under:
                        report.error("CONFIG/UI",
                                     f"{where}: under must be a non-empty key")
                    elif any(field in fields for field in
                             ("parentKey", "parentId", "parentAction")):
                        report.error("CONFIG/UI",
                                     f"{where}: under and parentKey/parentId/"
                                     "parentAction are mutually exclusive")
                    else:
                        references.append((under, scope, where, "under"))
                        own = const(fields.get("key"), "AstExprConstantString")
                        if own is not None:
                            hierarchy.append((own, under, scope, where))
                if kind is not None:
                    component_id = const(fields.get("id"), "AstExprConstantString")
                    if component_id is not None:
                        component_ids.append((component_id, scope, where))
                parent_id = const(fields.get("parentId"), "AstExprConstantString")
                if parent_id is not None:
                    references.append((parent_id, scope, where, "parentId"))
                minis = fields.get("minis")
                if minis and minis.get("type") == "AstExprTable":
                    for item in minis.get("items", []):
                        entry = item["value"]
                        if entry.get("type") != "AstExprTable":
                            continue
                        entry_fields = table_fields(entry)
                        # SPEC shape {key=...} and the current shape
                        # {id=..., visibleKey=..., squareKey=..., xKey=...}:
                        # every *Key field must reference an existing key,
                        # except the keys core generates for this very mini:
                        # invisibleKey=<id>MiniInvisible, movableKey=
                        # <id>MiniMovable and lockKey=<scaleKey>Locked need
                        # no declared default, like ScaleLocked components.
                        mini_id = const(entry_fields.get("id"),
                                        "AstExprConstantString")
                        scale_key = const(entry_fields.get("scaleKey"),
                                          "AstExprConstantString")
                        generated = {}
                        if mini_id is not None:
                            generated["invisibleKey"] = mini_id + "MiniInvisible"
                            generated["movableKey"] = mini_id + "MiniMovable"
                        if scale_key is not None:
                            generated["lockKey"] = scale_key + "Locked"
                            # Bootstrap registers <scaleKey>Locked for every
                            # mini with a scaleKey, declared or not.
                            keys.append((scale_key + "Locked", scope, where,
                                         True, "generated"))
                        referenced = False
                        for field, value in entry_fields.items():
                            if field == "key" or (field.endswith("Key")
                                                  and field not in ("xKey", "yKey")):
                                key = const(value, "AstExprConstantString")
                                if key is not None:
                                    referenced = True
                                    if generated.get(field) == key:
                                        keys.append((key, scope, where,
                                                     True, "generated"))
                                    elif field == "key" and "default" in entry_fields:
                                        keys.append((key, scope, where, True, "mini"))
                                    else:
                                        references.append((key, scope, where, "mini"))
                        if not referenced and "id" not in entry_fields:
                            report.error("CONFIG/UI",
                                         f"{where}: mini entry needs a key or an id")
    key_entries = [(name, scope, where, origin)
                   for name, scope, where, _has, origin in keys
                   if origin in ("component", "defaults", "keys")]
    for label, entries in (("config key", key_entries), ("page id", pages)):
        for index, entry in enumerate(entries):
            name, scope, where = entry[0], entry[1], entry[2]
            for other in entries[:index]:
                other_name, other_scope, other_where = other[0], other[1], other[2]
                same_origin = label != "config key" or entry[3] == other[3]
                composed_universal = label == "page id" and name == "indeed" and {
                    where.rsplit(":", 1)[0], other_where.rsplit(":", 1)[0]} == {
                    "core/pages.luau", "universal/init.luau"}
                if not composed_universal and same_origin and name == other_name and scopes_conflict(scope, other_scope):
                    report.error("CONFIG/UI",
                                 f"{where}: duplicate {label} '{name}' "
                                 f"(first declared at {other_where})")
                    break
    def visible(key, scope):
        return any(name == key and scopes_conflict(scope, other_scope)
                   for name, other_scope, _where, _has, _origin in keys)
    for key, scope, where, what in references:
        if what == "parentId":
            if not any(name == key and scopes_conflict(scope, other)
                       for name, other, _where in component_ids):
                report.error("CONFIG/UI",
                             f"{where}: parentId references unknown component "
                             f"id '{key}'")
        elif not visible(key, scope):
            report.error("CONFIG/UI",
                         f"{where}: {what} references unknown config key '{key}'")
    # under chains: no cycles, sensible depth (mirrors ui/pages).
    under_of = {}
    for own, under, scope, where in hierarchy:
        under_of.setdefault((own, scope), (under, where))
    for own, under, scope, where in hierarchy:
        seen, depth, current = {own}, 0, under
        while current is not None:
            depth += 1
            if current in seen or depth > 5:
                report.error("CONFIG/UI",
                             f"{where}: under chain is cyclic or too deep "
                             f"at '{current}'")
                break
            seen.add(current)
            nxt = under_of.get((current, scope))
            current = nxt[0] if nxt else None
    defaulted = {(name, scope) for name, scope, _where, has, _origin in keys if has}
    for key, scope, where in components:
        if key.endswith("ScaleLocked"):
            continue  # core generates <scaleKey>Locked=false for minis
        if not any(name == key and scopes_conflict(scope, other)
                   for name, other in defaulted):
            emit = report.warn if scope in dynamic_default_scopes else report.error
            emit("CONFIG/UI",
                         f"{where}: component key '{key}' has no default "
                         "(neither on the component nor in defaults)")


def load_catalog_module(root):
    candidates = [root / "indeed" / "tools" / "build_hub_catalog.py",
                  Path(__file__).resolve().parent / "tools" / "build_hub_catalog.py"]
    for candidate in candidates:
        if candidate.exists():
            spec = importlib.util.spec_from_file_location("build_hub_catalog", candidate)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            return module
    return None


# Fields the UI reads defensively with a real fallback (config source,
# always-true, empty table), so absence is a design choice, not dead wiring.
WIRING_OPTIONAL_API = {"desktop", "choices", "states", "miniScale",
                       "miniLocked", "miniAllowed", "capabilities",
                       "beforePresent", "translationCatalogs"}
WIRING_OPTIONAL_DECLARATIONS = {"defaults", "translations", "icon",
                                "closeText", "effectsEnabled",
                                "reducedMotion", "beforePresent",
                                "translationCatalogs", "title", "miniBalls"}


def _strip_comments(source):
    source = re.sub(r"--\[\[.*?\]\]", "", source, flags=re.S)
    return re.sub(r"--[^\n]*", "", source)


def check_wiring(report, root, modules):
    """bootstrap <-> UI contract: read fields must be delivered."""
    bootstrap = _strip_comments(
        (root / "core" / "bootstrap.luau").read_text(encoding="utf-8"))
    delivered_api = set(re.findall(r"\b(?:api|systemApi)\.(\w+)\s*=", bootstrap))
    delivered_api |= set(re.findall(r"\bapi\.(\w+)\s*=", bootstrap))
    create = bootstrap[bootstrap.index("createWindow({"):]
    create = create[:create.index("}, systemApi)")]
    delivered_declarations = set(re.findall(r"^\s{6}(\w+)\s*=", create, re.M))
    for module_id, path in sorted(modules.items()):
        if not module_id.startswith("ui/"):
            continue
        source = _strip_comments(path.read_text(encoding="utf-8"))
        for field in sorted(set(re.findall(r"\bapi\.(\w+)", source))):
            if field not in delivered_api and field not in WIRING_OPTIONAL_API:
                report.error("FIAÇÃO", f"{module_id}.luau reads api.{field} "
                                       "but core/bootstrap never delivers it")
        for field in sorted(set(re.findall(r"\bdeclarations\.(\w+)", source))):
            if field not in delivered_declarations \
                    and field not in WIRING_OPTIONAL_DECLARATIONS:
                report.error("FIAÇÃO", f"{module_id}.luau reads "
                                       f"declarations.{field} but "
                                       "core/bootstrap never delivers it")
    read_declarations = set()
    for module_id, path in modules.items():
        if module_id.startswith("ui/"):
            read_declarations |= set(re.findall(
                r"\bdeclarations\.(\w+)",
                _strip_comments(path.read_text(encoding="utf-8"))))
    for field in sorted(delivered_declarations - read_declarations):
        report.warn("FIAÇÃO", f"core/bootstrap delivers declarations.{field} "
                              "but no UI module reads it")


def check_generated_and_startup(report, root, modules, facts, top_imports,
                                skip_generated):
    for fact in facts.values():
        if fact.relative == "loader.luau" or fact.tree is None:
            continue
        returns = [stat for stat in fact.tree.get("body", [])
                   if stat.get("type") == "AstStatReturn"]
        if not returns:
            report.error("STARTUP",
                         f"{fact.relative}: module returns nothing; every module "
                         "returns one table")
    # Top-level import cycle (lazy imports inside functions are fine).
    state, stack = {}, []
    def visit(module_id):
        state[module_id] = "open"
        stack.append(module_id)
        for target in top_imports.get(module_id, []):
            if state.get(target) == "open":
                cycle = stack[stack.index(target):] + [target]
                report.error("STARTUP",
                             "top-level import cycle: " + " -> ".join(cycle))
            elif target not in state:
                visit(target)
        stack.pop()
        state[module_id] = "done"
    for module_id in sorted(top_imports):
        if module_id not in state:
            visit(module_id)
    catalog = load_catalog_module(root)
    if catalog is None:
        report.error("GERADOS", "indeed/tools/build_hub_catalog.py not found")
        return
    try:
        games = catalog.game_manifest(root, modules)
    except SystemExit as failure:
        report.error("STARTUP", str(failure))
        games = []
    claimed = {}
    for game in games:
        if game.get("always"):
            continue  # universal: never selected by place/universe
        for field in ("places", "universes"):
            for value in game[field]:
                marker = (field, value)
                if marker in claimed:
                    report.error("STARTUP",
                                 f"{field} id {value} claimed by both "
                                 f"'{claimed[marker]}' and '{game['id']}'")
                claimed[marker] = game["id"]
        access = game.get("access")
        if access:
            access_file = root / "access.luau"
            short_id = game["id"].rsplit("/", 1)[-1]
            if not access_file.exists() or short_id not in access_file.read_text():
                report.error("STARTUP",
                             f"game '{game['id']}' declares access '{access}' but "
                             "access.luau has no such allowlist")
    if skip_generated:
        report.warn("GERADOS", "skipped (--skip-generated)")
        return
    try:
        outputs = catalog.build(root)
    except SystemExit as failure:
        report.error("GERADOS", str(failure))
        return
    except Exception as failure:  # minify/AST failures surface as one error
        first = str(failure).strip().splitlines()[0] if str(failure).strip() else repr(failure)
        report.error("GERADOS", f"bundle generation failed: {first}")
        return
    for relative, expected in sorted(outputs.items()):
        path = root / relative
        if not path.exists():
            report.error("GERADOS", f"{relative} is missing; run "
                                    "indeed/tools/build_hub_catalog.py")
        elif path.read_text() != expected:
            report.error("GERADOS", f"{relative} does not match the sources; run "
                                    "indeed/tools/build_hub_catalog.py")


# --- Startup execution -------------------------------------------------------
# The harness template lives in indeed/startup_harness.luau; per run it is
# filled with the real loader source and the real dist bodies. The bundle
# loader is instrumented with an execution counter so the self-update
# handoff (old cached loader -> bundle loader, exactly once) is asserted.
def _long_string(text):
    level = 0
    while "]" + "=" * level + "]" in text:
        level += 1
    equals = "=" * level
    return f"[{equals}[{text}]{equals}]"


def find_luau(compile_bin, ast_bin):
    candidate = find_tool("LUAU_BIN", "luau")
    if candidate:
        return candidate
    for sibling_of in (compile_bin, ast_bin):
        if sibling_of:
            sibling = Path(sibling_of).parent / "luau"
            if sibling.exists():
                return str(sibling)
    return shutil.which("luau")


def check_startup_execution(report, root, luau_bin, require_tools):
    """Boot the real loader headlessly; see the STARTUP group docstring."""
    if not luau_bin:
        message = ("luau binary not found (LUAU_BIN or PATH); loader startup "
                   "execution cannot run")
        if require_tools:
            report.error("STARTUP", message + "; --require-tools makes this fatal")
        else:
            report.warn("STARTUP", message)
        return
    loader_path = root / "loader.luau"
    index_path = root / "dist" / "index.json"
    runtime_path = root / "dist" / "runtime.json"
    for path in (loader_path, index_path, runtime_path):
        if not path.exists():
            report.error("STARTUP",
                         f"{path.relative_to(root).as_posix()} is missing; "
                         "cannot execute loader startup")
            return
    try:
        bundle = json.loads(runtime_path.read_text())
    except (ValueError, OSError) as failure:
        report.error("STARTUP", f"dist/runtime.json is unreadable: {failure}")
        return
    modules = bundle.get("modules") or {}
    if "loader" not in modules:
        report.error("STARTUP", "dist/runtime.json has no loader module; "
                                "loader self-update cannot work")
        return
    bundle["modules"]["loader"] = (
        "_G.__exodusLoaderExecutions="
        "(_G.__exodusLoaderExecutions or 0)+1;"
        + modules["loader"]
    )
    template_path = root / "indeed" / "startup_harness.luau"
    if not template_path.exists():
        template_path = Path(__file__).resolve().parent / "startup_harness.luau"
    if not template_path.exists():
        report.error("STARTUP", "indeed/startup_harness.luau not found")
        return
    template = template_path.read_text()
    # Boot EVERY game by place id (plus universal): a schema crash in one
    # game must not hide behind the first game that happens to boot.
    targets = [(0, 0, "universal")]
    for game in bundle.get("games") or []:
        if not game.get("always") and game.get("places"):
            targets.append((int(game["places"][0]),
                            int(game["universes"][0]) if game.get("universes") else 0,
                            game["id"]))
    for place_id, game_id, expected in targets:
        harness = (template
                   .replace("__INDEX_BODY__", _long_string(index_path.read_text()))
                   .replace("__RUNTIME_BODY__", _long_string(json.dumps(bundle)))
                   .replace("__LOADER_SOURCE__", _long_string(loader_path.read_text()))
                   .replace("__EXPECTED_PROFILE__", json.dumps(expected))
                   .replace("__BUNDLE_REVISION__",
                            json.dumps(bundle.get("revision") or ""))
                   .replace("__PLACE_ID__", str(place_id))
                   .replace("__GAME_ID__", str(game_id)))
        with tempfile.TemporaryDirectory(prefix="exodus-validate-") as tmp:
            harness_path = Path(tmp) / "startup-harness.luau"
            harness_path.write_text(harness)
            try:
                result = subprocess.run([luau_bin, str(harness_path)],
                                        capture_output=True, text=True, timeout=30)
            except subprocess.TimeoutExpired:
                report.error("STARTUP", f"loader startup ({expected}) timed out (30s)")
                continue
        output = (result.stdout or "") + (result.stderr or "")
        if result.returncode == 0 and "EXODUS_STARTUP_OK" in output:
            continue
        failures = [line.split("EXODUS_STARTUP_FAIL ", 1)[1]
                    for line in output.splitlines()
                    if "EXODUS_STARTUP_FAIL " in line]
        if failures:
            for failure in failures[:20]:
                report.error("STARTUP", f"loader startup ({expected}): {failure}")
        else:
            tail = [line.strip() for line in output.splitlines() if line.strip()]
            detail = tail[-1] if tail else f"luau exited {result.returncode}"
            report.error("STARTUP", f"loader startup ({expected}) failed: {detail}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-tools", action="store_true",
                        help="missing Luau tools are a hard error")
    parser.add_argument("--skip-generated", action="store_true",
                        help="do not compare dist/ against the sources")
    parser.add_argument("--hub", default="all",
                        help="compatibility selector; validation is whole-tree")
    parser.add_argument("--root", type=Path, default=ROOT,
                        help="hub root (default: derived from this file)")
    args = parser.parse_args()
    started = time.monotonic()
    root = args.root.resolve()
    report = Report()
    modules = module_files(root)
    if not modules:
        report.error("STARTUP", f"{root}: no .luau modules found")
    checks_dir = root / "indeed" / "checks"
    if not checks_dir.is_dir():
        checks_dir = Path(__file__).resolve().parent / "checks"
    roblox = load_allowlist(checks_dir, "roblox-globals.txt")
    executor = load_allowlist(checks_dir, "executor-globals.txt")
    services = load_allowlist(checks_dir, "roblox-services.txt")
    compile_bin = find_tool("LUAU_COMPILE_BIN", "luau-compile")
    ast_bin = find_tool("LUAU_AST_BIN", "luau-ast")
    if ast_bin:
        # The catalog builder only honors LUAU_AST_BIN/PATH; hand it the
        # binary found via LUAU_BIN so one variable configures everything.
        os.environ.setdefault("LUAU_AST_BIN", ast_bin)
    check_syntax(report, root, modules, compile_bin, ast_bin, args.require_tools)
    facts = parse_asts(report, root, modules, ast_bin)
    if facts:
        check_globals_and_boundary(report, facts, roblox, executor, services)
        top_imports = check_api(report, facts, modules)
        check_config(report, facts, game_scopes(modules))
        check_wiring(report, root, modules)
        check_generated_and_startup(report, root, modules, facts, top_imports,
                                    args.skip_generated)
    if modules:
        check_startup_execution(report, root,
                                find_luau(compile_bin, ast_bin),
                                args.require_tools)
    elapsed = time.monotonic() - started
    for group in GROUPS:
        errors = sorted(set(report.errors[group]))
        warnings = sorted(set(report.warnings[group]))
        print(f"== {group} ({len(errors)} erros, {len(warnings)} avisos) ==")
        for message in errors:
            print(f"  ERRO  {message}")
        for message in warnings:
            print(f"  aviso {message}")
    total = report.total_errors()
    warnings = sum(len(set(items)) for items in report.warnings.values())
    print(f"\n{len(modules)} módulos, {total} erros, {warnings} avisos, "
          f"{elapsed:.2f}s")
    print("VALIDAÇÃO FALHOU" if total else "VALIDAÇÃO OK")
    return 1 if total else 0


if __name__ == "__main__":
    raise SystemExit(main())
