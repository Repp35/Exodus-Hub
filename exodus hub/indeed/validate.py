# [[ validate ]]

# imports
from pathlib import Path
import argparse
import os
import sys
import time

# state
ROOT = Path(__file__).resolve().parents[1]

# code
sys.path.insert(0, str(Path(__file__).resolve().parent))

# imports
from validation.boundaries import check_api, check_globals_and_boundary  # noqa: E402
from validation.config_contract import check_config  # noqa: E402
from validation.foundation import (GROUPS, Report, check_syntax, find_tool,  # noqa: E402
                                   game_scopes, load_allowlist, parse_asts)
from validation.module_layout import module_files  # noqa: E402
from validation.startup import (check_generated_and_startup,  # noqa: E402
                                check_startup_execution, check_bridge,
                                find_luau)

# helpers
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
    checks_dir = root / "indeed" / "validation" / "checks"
    if not checks_dir.is_dir():
        checks_dir = Path(__file__).resolve().parent / "validation" / "checks"
    roblox = load_allowlist(checks_dir, "roblox_globals.txt")
    executor = load_allowlist(checks_dir, "executor_globals.txt")
    services = load_allowlist(checks_dir, "roblox_services.txt")
    compile_bin = find_tool("LUAU_COMPILE_BIN", "luau-compile")
    ast_bin = find_tool("LUAU_AST_BIN", "luau-ast")
    if ast_bin:
        os.environ.setdefault("LUAU_AST_BIN", ast_bin)
    check_syntax(report, root, modules, compile_bin, ast_bin, args.require_tools)
    facts = parse_asts(report, root, modules, ast_bin)
    if facts:
        check_globals_and_boundary(report, facts, roblox, executor, services)
        top_imports = check_api(report, facts, modules)
        check_config(report, facts, game_scopes(modules))
        check_bridge(report, root, modules)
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

# code
if __name__ == "__main__":
    raise SystemExit(main())
