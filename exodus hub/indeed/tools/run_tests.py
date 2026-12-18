"""Thin shell over indeed/validate.py (the one holistic check).

Accepts the workflow's historical arguments: --hub is a compatibility
selector (validation always covers the whole tree) and --require-tools
is forwarded, making missing Luau tools a hard error.
"""
from pathlib import Path
import argparse
import subprocess
import sys

VALIDATE = Path(__file__).resolve().parents[1] / "validate.py"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hub", default="all",
                        help="compatibility selector; validation is always whole-tree")
    parser.add_argument("--require-tools", action="store_true")
    args = parser.parse_args()
    command = [sys.executable, str(VALIDATE)]
    if args.require_tools:
        command.append("--require-tools")
    return subprocess.run(command).returncode


if __name__ == "__main__":
    raise SystemExit(main())
