"""Build dist/runtime.json + dist/index.json from the source tree.

Bundle format (SPEC):
  index.json:   {"version": 1, "revision": "<sha256>", "generated": "..."}
  runtime.json: {"version": 1, "revision": "<sha256>",
                 "modules": {"core/config": "<minified source>", ...},
                 "games": [{"id", "module", "title", "places",
                            "universes", "access"?}, ...]}

Module id = path relative to the hub root without ".luau" (loader.luau is
module "loader", so an update can re-execute the new loader from the
pending bundle). Only the new structure is bundled (indeed/layout.py):
legacy files still in the repo are ignored.

Game entries are games/*.luau and games/**/init.luau, plus
universal/init.luau: universal is a game like the others, except it is
always present -- it enters the manifest with id "universal" and
"always": true, first in the list, and never takes part in
place/universe selection (declaring places/universes/access there is an
error). Its absence is an error too. Their manifest
fields (title/places/universes/access) are extracted by parsing the
declaration table with luau-ast -- the declaration is never executed, so
generation has no side effects and needs no stub environment. The
returned table may be a literal or a local assigned a literal earlier in
the file; title/places/universes/access must be literals when present
(places/universes default to []). Game order follows core/registry.luau
when it exists (string literals matching game ids, in order), otherwise
sorted by id. "module" is the full module id of the declaration; "id" is
the short game id (path under games/, without "/init").

Deterministic: same sources -> byte-identical files. revision is the
sha256 of the canonical {"modules", "games"} payload; "generated" is a
fixed producer tag, never a clock, so --check is stable.

--check compares without writing. Minification reuses minify.py and
needs luau-ast (LUAU_AST_BIN or PATH); without it this fails loudly
instead of emitting an unminified bundle CI would reject.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from layout import module_files  # noqa: E402
from minify import minify  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
GENERATED_TAG = "indeed/tools/build_hub_catalog.py"


def ast_of(path):
    binary = os.environ.get("LUAU_AST_BIN") or shutil.which("luau-ast")
    if not binary:
        raise SystemExit(
            "luau-ast required (set LUAU_AST_BIN or put luau-ast on PATH); "
            "refusing to emit an unminified bundle"
        )
    result = subprocess.run([binary, str(path)], capture_output=True, text=True)
    if result.returncode:
        raise SystemExit(f"{path}: luau-ast failed:\n{result.stderr or result.stdout}")
    return json.loads(result.stdout)["root"]


def literal(node):
    """Python value of a literal AST node, or raise ValueError."""
    kind = node.get("type") if node else None
    if kind in ("AstExprConstantString", "AstExprConstantNumber", "AstExprConstantBool"):
        return node["value"]
    if kind == "AstExprConstantNil":
        return None
    if kind == "AstExprUnary" and node.get("op") == "Minus":
        value = literal(node["expr"])
        if isinstance(value, (int, float)):
            return -value
    if kind == "AstExprTable":
        items = node.get("items", [])
        if all(item["kind"] == "item" for item in items):
            return [literal(item["value"]) for item in items]
        table = {}
        for item in items:
            key = item.get("key") or {}
            if key.get("type") != "AstExprConstantString":
                raise ValueError("non-string table key")
            table[key["value"]] = literal(item["value"])
        return table
    raise ValueError(f"not a literal ({kind})")


def declaration_table(tree, path):
    """The table a game module returns: literal, or local = literal."""
    locals_ = {}
    returned = None
    for stat in tree.get("body", []):
        if stat.get("type") == "AstStatLocal":
            for var, value in zip(stat["vars"], stat.get("values", [])):
                if value.get("type") == "AstExprTable":
                    locals_[var["name"]] = value
        elif stat.get("type") == "AstStatAssign":
            # Forward-declared local assigned a literal table later:
            # local declaration; declaration = { ... }; return declaration
            for var, value in zip(stat.get("vars", []), stat.get("values", [])):
                if var.get("type") == "AstExprLocal" and value.get("type") == "AstExprTable":
                    locals_[var["local"]["name"]] = value
        elif stat.get("type") == "AstStatReturn" and stat.get("list"):
            returned = stat["list"][0]
    if returned is None:
        raise SystemExit(f"{path}: game declaration must return a table")
    if returned.get("type") == "AstExprLocal":
        name = returned["local"]["name"]
        if name in locals_:
            return locals_[name]
        raise SystemExit(f"{path}: returned local '{name}' is not a literal table")
    if returned.get("type") != "AstExprTable":
        raise SystemExit(f"{path}: game declaration must return a literal table")
    return returned


def game_manifest(root, modules):
    games = []
    for module_id, path in modules.items():
        parts = module_id.split("/")
        if module_id == "universal/init":
            game_id = "universal"
        elif parts[0] != "games":
            continue
        elif len(parts) == 2:
            game_id = parts[1]
        elif parts[-1] == "init" and len(parts) >= 3:
            game_id = parts[-2]
        else:
            continue  # submodule of a game, not a declaration
        table = declaration_table(ast_of(path), path)
        fields = {}
        for item in table.get("items", []):
            key = (item.get("key") or {}).get("value")
            if key in ("title", "places", "universes", "access"):
                try:
                    fields[key] = literal(item["value"])
                except ValueError:
                    raise SystemExit(
                        f"{path}: '{key}' must be a literal in the declaration "
                        "(the generator parses it, never executes it)"
                    )
        title = fields.get("title")
        if not isinstance(title, str) or not title.strip():
            raise SystemExit(f"{path}: declaration needs a literal title")
        entry = {"id": game_id, "module": module_id, "title": title}
        for field in ("places", "universes"):
            values = fields.get(field, [])
            if not isinstance(values, list) or any(
                type(value) is not int or value <= 0 for value in values
            ):
                raise SystemExit(f"{path}: '{field}' must be a list of positive ids")
            if len(set(values)) != len(values):
                raise SystemExit(f"{path}: duplicate ids in '{field}'")
            entry[field] = values
        if fields.get("access") is not None:
            if not isinstance(fields["access"], str):
                raise SystemExit(f"{path}: 'access' must be a string")
            entry["access"] = fields["access"]
        if game_id == "universal":
            if entry["places"] or entry["universes"] or "access" in entry:
                raise SystemExit(
                    f"{path}: universal is always present and never selected "
                    "by place/universe; do not declare places/universes/access")
            entry["always"] = True
        games.append(entry)
    ids = [game["id"] for game in games]
    if len(set(ids)) != len(ids):
        raise SystemExit(f"duplicate game ids: {sorted(ids)}")
    if "universal" not in ids:
        raise SystemExit(
            "universal/init.luau is missing: universal is a declarative "
            "integration like the games, always present (id 'universal')")
    # Registry order wins when present; unknown ids keep sorted order last.
    order = []
    registry = root / "core" / "registry.luau"
    if registry.exists():
        known = set(ids)

        def collect(node):
            if isinstance(node, dict):
                if node.get("type") == "AstExprConstantString" and node["value"] in known:
                    if node["value"] not in order:
                        order.append(node["value"])
                for value in node.values():
                    collect(value)
            elif isinstance(node, list):
                for value in node:
                    collect(value)

        collect(ast_of(registry))
    rank = {game_id: index for index, game_id in enumerate(order)}
    # Universal first (always loaded), then registry order, then by id.
    games.sort(key=lambda game: (game["id"] != "universal",
                                 rank.get(game["id"], len(order)), game["id"]))
    return games


def build(root):
    """Return {relative path: text} for dist/index.json + dist/runtime.json."""
    modules = module_files(root)
    if not modules:
        raise SystemExit(f"{root}: no .luau modules found")
    sources = {module_id: path.read_text() for module_id, path in modules.items()}
    with ThreadPoolExecutor(max_workers=min(8, (os.cpu_count() or 4))) as pool:
        minified = dict(zip(sources, pool.map(minify, sources.values())))
    games = game_manifest(root, modules)
    payload = {"modules": minified, "games": games}
    canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True,
                           separators=(",", ":"))
    revision = hashlib.sha256(canonical.encode("utf-8")).hexdigest()
    runtime = {"version": 1, "revision": revision, **payload}
    index = {"version": 1, "revision": revision, "generated": GENERATED_TAG}
    dump = lambda data: json.dumps(data, ensure_ascii=False, sort_keys=True,
                                   separators=(",", ":")) + "\n"
    # The repo-root loader.luau is the public entry point and is
    # GENERATED from the hub loader: one source, no silent divergence.
    root_loader = (
        "-- GENERATED by exodus hub/indeed/tools/build_hub_catalog.py from\n"
        "-- exodus hub/loader.luau -- do not edit by hand.\n"
        + sources["loader"]
    )
    return {"dist/runtime.json": dump(runtime), "dist/index.json": dump(index),
            "../loader.luau": root_loader}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="compare committed dist/ with sources, write nothing")
    parser.add_argument("--root", type=Path, default=ROOT,
                        help="hub root (default: derived from this file)")
    args = parser.parse_args()
    root = args.root.resolve()
    outputs = build(root)
    stale = []
    for relative, expected in sorted(outputs.items()):
        path = root / relative
        if args.check:
            if not path.exists() or path.read_text() != expected:
                stale.append(relative)
        elif not path.exists() or path.read_text() != expected:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(expected)
            stale.append(relative)
    if args.check and stale:
        raise SystemExit(
            "Generated files are stale: " + ", ".join(stale)
            + "; run indeed/tools/build_hub_catalog.py"
        )
    revision = json.loads(outputs["dist/index.json"])["revision"]
    action = "checked" if args.check else ("updated " + ", ".join(stale) if stale else "already current")
    print(f"Bundle {action}; revision {revision[:12]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
