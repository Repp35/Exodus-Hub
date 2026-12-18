"""No-op: the loader no longer embeds a notification surface.

Kept as an entrypoint because the current workflow calls it (build and
verify). Both modes succeed without touching the tree; the tiny loader
error toast is plain loader code, and the real notify system lives in
ui/notify.luau inside the bundle.
"""
import argparse


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("mode", nargs="?", choices=("verify", "check"))
    parser.parse_args()
    print("Notification surface: nothing embedded anymore, OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
