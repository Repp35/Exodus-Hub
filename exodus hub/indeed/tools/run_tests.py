# [[ run_tests ]]

# imports
from pathlib import Path
import argparse
import subprocess
import sys

# state
VALIDATE = Path(__file__).resolve().parents[1] / "validate.py"

# helpers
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

# code
if __name__ == "__main__":
    raise SystemExit(main())
