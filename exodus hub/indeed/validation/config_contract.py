# [[ config_contract ]]

# imports
from pathlib import Path
from validation.foundation import (chain_root, const, line_of, number_value,
                                   root_name, scope_of, scopes_conflict,
                                   table_fields)

# state
COMPONENT_KINDS = {"toggle", "checkbox", "slider", "scroll", "number",
                   "button", "dropdown", "selection", "keybind", "color",
                   "input", "textInput", "display", "label", "group", "click",
                   "warning", "readout", "custom", "segmented", "rate_selector",
                   "multiSelect", "tabs", "colorPicker", "paragraph", "alert",
                   "divider", "progressBar", "mini", "row"}
KEYED_KINDS = {"toggle", "checkbox", "slider", "scroll", "number",
               "dropdown", "selection", "keybind", "color", "colorPicker",
               "input", "textInput", "segmented", "rate_selector"}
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

# helpers
def default_problem(kind, fields):
    default = fields.get("default")
    if default is None:
        return None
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
    keys = []
    pages = []
    references = []
    component_ids = []
    hierarchy = []
    components = []
    dynamic_default_scopes = set()
    with_part_nodes = set()
    for fact in facts.values():
        rel = fact.relative
        scope = scope_of(fact.module_id, prefixes)
        declaration_file = not rel.startswith("ui/") and Path(rel).stem != "loader"
        if declaration_file:
            for node, _depth in fact.nodes:
                if node.get("type") == "AstStatAssign":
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
                defaults = fields.get("defaults")
                if defaults and defaults.get("type") == "AstExprTable":
                    for key, _value in table_fields(defaults).items():
                        keys.append((key, scope, where, True, "defaults"))
                keys_map = fields.get("keys")
                if keys_map and keys_map.get("type") == "AstExprTable" and any(
                        sibling in fields for sibling in
                        ("pages", "sections", "defaults", "minis", "additions")):
                    for key, value in table_fields(keys_map).items():
                        if const(value, "AstExprConstantString") is not None:
                            keys.append((key, scope, where, True, "keys"))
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
                composed_universal = label == "page id" and {
                    where.rsplit(":", 1)[0].split("/")[0],
                    other_where.rsplit(":", 1)[0].split("/")[0]} == {"core", "universal"}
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
            continue
        if not any(name == key and scopes_conflict(scope, other)
                   for name, other in defaulted):
            emit = report.warn if scope in dynamic_default_scopes else report.error
            emit("CONFIG/UI",
                         f"{where}: component key '{key}' has no default "
                         "(neither on the component nor in defaults)")
