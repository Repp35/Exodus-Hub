# [[ boundaries ]]

# imports
from pathlib import Path
from validation.foundation import chain_root, const, line_of, root_name

# state
API_FIELDS = {"config", "notify", "scope", "character", "scheduler",
              "services", "player", "env", "import", "ui", "log", "isActive"}
API_SUBFIELDS = {"config": {"get", "set", "observe", "has"},
                 "scheduler": {"every", "onRender", "onPhysics"},
                 "env": {"get", "has", "fn"}}
GUI_CLASSES = {
    "ScreenGui", "BillboardGui", "SurfaceGui", "Frame", "CanvasGroup",
    "ScrollingFrame", "TextLabel", "TextButton", "TextBox", "ImageLabel",
    "ImageButton", "ViewportFrame", "VideoFrame", "Highlight",

# code
}

# helpers
def check_globals_and_boundary(report, facts, roblox, executor, services):
    for fact in facts.values():
        rel = fact.relative
        in_ui = rel.startswith("ui/")
        seen_globals = set()
        for node, _depth in fact.nodes:
            kind = node.get("type")
            if kind == "AstExprGlobal":
                name = node["global"]
                if (name, line_of(node)) in seen_globals:
                    continue
                seen_globals.add((name, line_of(node)))
                if name in executor:
                    if Path(rel).stem not in ("loader", "env"):
                        report.error("GLOBAL EXECUTOR",
                                     f"{rel}:{line_of(node)}: bare executor global "
                                     f"'{name}'; use env.get(\"{name}\")")
                elif name not in roblox:
                    report.error("GLOBAL ROBLOX",
                                 f"{rel}:{line_of(node)}: unknown global '{name}'")
            elif kind == "AstExprIndexName" and node["index"] == "TweenService":
                report.error("FRONTEIRA UI",
                             f"{rel}:{line_of(node)}: TweenService; "
                             "the UI has no animations")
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
                    elif first == "TweenService":
                        report.error("FRONTEIRA UI",
                                     f"{rel}:{line_of(node)}: TweenService; "
                                     "the UI has no animations")
                elif method == "new":
                    owner = root_name(func.get("expr"))
                    if owner == "Instance" and not in_ui and Path(rel).stem != "loader":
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
        check_api_fields = not rel.startswith("ui/") and Path(rel).stem != "bootstrap"
        seen_api = set()
        imports = []
        api_bindings = set()
        for node, _depth in fact.nodes:
            if node.get("type") == "AstExprFunction":
                for arg in node.get("args", []):
                    if arg.get("name") == "api":
                        api_bindings.add((arg["location"], "api"))
            elif node.get("type") == "AstStatLocal":
                values = node.get("values", [])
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
                    else:
                        def owner(module_id):
                            parts = module_id.split("/")
                            if parts[0] != "games":
                                return parts[0]
                            return "/".join(parts[:2])
                        source_owner, target_owner = owner(fact.module_id), owner(target)
                        shared = target_owner.endswith("/shared") and source_owner.rsplit("/", 1)[0] == target_owner.rsplit("/", 1)[0]
                        allowed = (
                            source_owner == target_owner
                            or shared
                            or (source_owner.startswith("games/") and target_owner == "universal")
                            or target.rsplit("/", 1)[-1] == "env"
                            or fact.module_id.rsplit("/", 1)[-1] in ("loader", "bootstrap")
                            or (source_owner == "ui" and target_owner in ("ui", "core"))
                            or (source_owner == "core" and target_owner == "core")
                            or (source_owner == "access")
                        )
                        if not allowed:
                            report.error("FRONTEIRA UI",
                                         f"{rel}:{line_of(node)}: import(\"{target}\") "
                                         "crosses the dependency boundary")
                        if depth == 0:
                            imports.append(target)
        top_level_imports[fact.module_id] = imports
    return top_level_imports
