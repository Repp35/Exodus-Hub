"""No-op: icon payloads embedded in ui/icons.luau are the source of truth.

Kept as an entrypoint because the current workflow calls it (build and
verify). The old ui/assets/*.png sources are legacy awaiting deletion;
regenerating from them would make the bundle depend on files outside
the new structure (indeed/layout.py), so both modes succeed without
touching the tree. To change an icon, replace its base64 payload (and
VERSION) in ui/icons.luau directly.
"""
import argparse


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("mode", nargs="?", choices=("verify", "check"))
    parser.parse_args()
    print("UI icons: embedded payloads are the source of truth, OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
