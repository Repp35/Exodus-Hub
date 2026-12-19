"""Retired no-op: ui/icons.luau draws every icon with shapes (vector).

Kept as an entrypoint because the current workflow calls it (build and
verify). The old ui/assets/*.png sources are legacy awaiting deletion;
regenerating from them would make the bundle depend on files outside
the new structure (indeed/layout.py), so both modes succeed without
touching the tree. To change an icon, edit indeed/tools/icons/<name>.svg
and run indeed/tools/svg_to_icons.py.
"""
import argparse


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("mode", nargs="?", choices=("verify", "check"))
    parser.parse_args()
    print("UI icons: drawn with shapes in ui/icons.luau, OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
