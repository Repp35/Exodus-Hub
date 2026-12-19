# [[ startup ]]

# imports
from pathlib import Path
import importlib.util
import json
import os
import re
import shutil
import subprocess
import tempfile
from validation.foundation import find_tool

# helpers
def load_catalog_module(root):
    candidates = [root / "indeed" / "build" / "hub_catalog.py",
                  Path(__file__).resolve().parents[1] / "build" / "hub_catalog.py"]
    for candidate in candidates:
        if candidate.exists():
            spec = importlib.util.spec_from_file_location("hub_catalog", candidate)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            return module
    return None

# state
WIRING_OPTIONAL_API = {"desktop", "choices", "states", "miniScale",
                       "miniLocked", "miniAllowed", "capabilities",
                       "beforePresent", "translationCatalogs"}
WIRING_OPTIONAL_DECLARATIONS = {"defaults", "translations", "icon",
                                "closeText", "beforePresent",
                                "translationCatalogs", "title", "miniBalls"}

# helpers
def _strip_comments(source):
    source = re.sub(r"--\[\[.*?\]\]", "", source, flags=re.S)
    return re.sub(r"--[^\n]*", "", source)
def check_bridge(report, root, modules):
    bridge = next(
        (path for module_id, path in sorted(modules.items())
         if module_id.startswith("core/")
         and "createWindow({" in _strip_comments(path.read_text(encoding="utf-8"))),
        None)
    if bridge is None:
        report.error("FIAÇÃO", "no core module creates the window")
        return
    bootstrap = _strip_comments(bridge.read_text(encoding="utf-8"))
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
                                       "but the bridge never delivers it")
        for field in sorted(set(re.findall(r"\bdeclarations\.(\w+)", source))):
            if field not in delivered_declarations \
                    and field not in WIRING_OPTIONAL_DECLARATIONS:
                report.error("FIAÇÃO", f"{module_id}.luau reads "
                                       f"declarations.{field} but "
                                       "the bridge never delivers it")
    read_declarations = set()
    for module_id, path in modules.items():
        if module_id.startswith("ui/"):
            read_declarations |= set(re.findall(
                r"\bdeclarations\.(\w+)",
                _strip_comments(path.read_text(encoding="utf-8"))))
    for field in sorted(delivered_declarations - read_declarations):
        report.warn("FIAÇÃO", f"the bridge delivers declarations.{field} "
                              "but no UI module reads it")
def check_generated_and_startup(report, root, modules, facts, top_imports,
                                skip_generated):
    for fact in facts.values():
        if Path(fact.relative).stem == "loader" or fact.tree is None:
            continue
        returns = [stat for stat in fact.tree.get("body", [])
                   if stat.get("type") == "AstStatReturn"]
        if not returns:
            report.error("STARTUP",
                         f"{fact.relative}: module returns nothing; every module "
                         "returns one table")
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
        report.error("GERADOS", "indeed/build/hub_catalog.py not found")
        return
    try:
        games = catalog.game_manifest(root, modules)
    except SystemExit as failure:
        report.error("STARTUP", str(failure))
        games = []
    claimed = {}
    for game in games:
        if game.get("always"):
            continue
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
            short_id = game["id"].rsplit("/", 1)[-1]
            declared = any(short_id in path.read_text()
                           for path in root.glob("*.luau"))
            if not declared:
                report.error("STARTUP",
                             f"game '{game['id']}' declares access '{access}' but "
                             "no root module has such allowlist")
    if skip_generated:
        report.warn("GERADOS", "skipped (--skip-generated)")
        return
    try:
        outputs = catalog.build(root)
    except SystemExit as failure:
        report.error("GERADOS", str(failure))
        return
    except Exception as failure:
        first = str(failure).strip().splitlines()[0] if str(failure).strip() else repr(failure)
        report.error("GERADOS", f"bundle generation failed: {first}")
        return
    for relative, expected in sorted(outputs.items()):
        path = root / relative
        if not path.exists():
            report.error("GERADOS", f"{relative} is missing; run "
                                    "indeed/build/hub_catalog.py")
        elif path.read_text() != expected:
            report.error("GERADOS", f"{relative} does not match the sources; run "
                                    "indeed/build/hub_catalog.py")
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
    template_path = root / "indeed" / "validation" / "startup_harness.luau"
    if not template_path.exists():
        template_path = Path(__file__).resolve().parent / "startup_harness.luau"
    if not template_path.exists():
        report.error("STARTUP", "indeed/validation/startup_harness.luau not found")
        return
    template = template_path.read_text()
    targets = [(0, 0, game["id"]) for game in bundle.get("games") or []
               if game.get("always")]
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
