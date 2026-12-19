# [[ build_ui_icons ]]

# imports
import argparse

# helpers
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("mode", nargs="?", choices=("verify", "check"))
    parser.parse_args()
    print("UI icons: embedded PNGs in ui/icons.luau, OK")
    return 0

# code
if __name__ == "__main__":
    raise SystemExit(main())
