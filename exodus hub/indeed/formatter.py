"""Format Luau with StyLua; --check never changes files.

Binary resolution: $STYLUA_BIN, then `stylua` on PATH, then the binary
committed in the repo at indeed/formatting/resources/stylua-linux-x86_64
(the current workflow relies on that one; the new validate.yml downloads
StyLua with cache and points STYLUA_BIN at it instead). The config is
indeed/formatting/resources/stylua.toml when present.

Paths that do not exist are skipped silently with exit 0, and so are
legacy paths outside the new structure (indeed/layout.py): the current
workflow still formats the old generated catalogs
(exodus hub/core/catalog.luau, exodus hub/hubs/catalog.luau), and that
step must keep passing while those files await deletion. If no path
contains a .luau file of the new structure, that is also success.
"""
from pathlib import Path
import argparse
import hashlib
import os
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from layout import is_module  # noqa: E402
RESOURCES = Path(__file__).resolve().parent / "formatting" / "resources"


def find_binary():
    candidate = os.environ.get("STYLUA_BIN") or shutil.which("stylua")
    if candidate:
        return candidate
    bundled = RESOURCES / "stylua-linux-x86_64"
    return str(bundled) if bundled.exists() else None


def collect(paths):
    files = set()
    for path in paths:
        if not path.exists():
            continue  # deleted catalogs and friends: tolerated, see docstring
        candidates = path.rglob("*.luau") if path.is_dir() else [path]
        for candidate in candidates:
            if candidate.suffix != ".luau":
                continue
            # Only the new structure is formatted (indeed/layout.py);
            # legacy files still in the repo are left untouched, and
            # explicit legacy paths (the old generated catalogs the
            # workflow still names) are skipped, not errors.
            try:
                relative = candidate.resolve().relative_to(ROOT)
            except ValueError:
                continue
            if not is_module(relative):
                continue
            files.add(candidate.resolve())
    return sorted(files)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--in-place", action="store_true")
    parser.add_argument("paths", nargs="*", type=Path, default=[ROOT])
    args = parser.parse_args()
    files = collect(args.paths)
    if not files:
        print("formatter: no Luau files in the given paths, nothing to do")
        return 0
    binary = find_binary()
    if not binary:
        print("formatter: StyLua not found (set STYLUA_BIN, put stylua on PATH, "
              f"or restore {RESOURCES / 'stylua-linux-x86_64'})", file=sys.stderr)
        return 2
    base = [binary, "--verify"]
    config = RESOURCES / "stylua.toml"
    if config.exists():
        base += ["--config-path", str(config)]
    if not args.in_place:
        base.append("--check")
    batches = [files[i:i + 200] for i in range(0, len(files), 200)]

    def fingerprint():
        return [hashlib.sha256(path.read_bytes()).digest() for path in files]

    # StyLua can need a second pass to reach a fixed point on some inputs.
    for _ in range(4 if args.in_place else 1):
        before = fingerprint()
        for batch in batches:
            result = subprocess.run(base + [str(path) for path in batch])
            if result.returncode:
                return result.returncode
        if not args.in_place or fingerprint() == before:
            return 0
    print("formatter: StyLua did not reach a stable format after four passes",
          file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
