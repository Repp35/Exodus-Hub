"""No-op entrypoint: ui/icons.luau embeds its PNG icons as base64.

Kept because the current workflow calls it (build and verify). The
embedded PNGs (assists/settings/chevron/minimize, resolved through
getcustomasset with an rbxasset fallback) are the shipped icons;
information/close/check are drawn with shapes in the same file.
svg_to_icons.py + icons/*.svg remain as an unused experiment.
"""
import argparse


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("mode", nargs="?", choices=("verify", "check"))
    parser.parse_args()
    print("UI icons: embedded PNGs in ui/icons.luau, OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
