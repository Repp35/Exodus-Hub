"""Format Luau: title, directives, section comments, StyLua. Nothing else.

The formatter owns the shape of every module:
  line 1   -- [[ name ]]          title, name only, no explanation
  line 2   --!optimize 2          directives (--!native kept when present)
  inside   -- section-name        section comments, one kebab word
Every other comment is removed: no explanation in code. Blank lines
exist only below the title, below the config declaration, above a
section comment and above the module's last return; every other blank
line is removed and those four are guaranteed. StyLua then
indents/minifies per indeed/formatting/resources/stylua.toml, which is
what keeps the code readable without blank lines.

--check never changes files and fails when a file is not in this shape.
Paths that do not exist or are outside the structure (indeed/layout.py)
are skipped silently with exit 0.
"""
from pathlib import Path
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from layout import is_module  # noqa: E402
RESOURCES = Path(__file__).resolve().parent / "formatting" / "resources"

SECTION = re.compile(r"^\s*-- [a-z][a-z0-9-]*\s*$")
TITLE = re.compile(r"^-- \[\[ (.+?)(?: \]\])?$")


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
            continue
        candidates = path.rglob("*.luau") if path.is_dir() else [path]
        for candidate in candidates:
            if candidate.suffix != ".luau":
                continue
            try:
                relative = candidate.resolve().relative_to(ROOT)
            except ValueError:
                continue
            if not is_module(relative) and relative.parts[:1] != ("indeed",):
                continue
            files.add(candidate.resolve())
    return sorted(files)


def strip_comments(source):
    """Remove every comment except directives and section comments.

    Lexes strings (quoted, long, interpolated) so -- inside a string is
    never touched. A removed full-line comment removes its line; a
    removed trailing comment leaves the code, right-trimmed.
    """
    out = []
    i, n = 0, len(source)
    line_start = 0  # index in out where current line began
    code_on_line = False
    while i < n:
        char = source[i]
        if char == "\n":
            out.append(char)
            line_start = len(out)
            code_on_line = False
            i += 1
            continue
        if char in "\"'`":
            end = i + 1
            while end < n:
                if source[end] == "\\":
                    end += 2
                    continue
                if source[end] == char:
                    end += 1
                    break
                if source[end] == "\n" and char != "`":
                    break
                end += 1
            out.append(source[i:end])
            code_on_line = True
            i = end
            continue
        if char == "[" and re.match(r"\[=*\[", source[i:]):
            level = re.match(r"\[(=*)\[", source[i:]).group(1)
            close = "]" + level + "]"
            end = source.find(close, i)
            end = n if end < 0 else end + len(close)
            out.append(source[i:end])
            code_on_line = "\n" not in source[i:end] and code_on_line or True
            if "\n" in source[i:end]:
                line_start = len(out)
            i = end
            continue
        if source.startswith("--", i):
            long = re.match(r"--\[(=*)\[", source[i:])
            if long:
                close = "]" + long.group(1) + "]"
                end = source.find(close, i)
                end = n if end < 0 else end + len(close)
                i = end
                continue
            end = source.find("\n", i)
            end = n if end < 0 else end
            comment = source[i:end]
            if comment.startswith("--!") or (not code_on_line and SECTION.match(comment)):
                out.append(comment.rstrip())
                code_on_line = True
            elif not code_on_line:
                del out[line_start:]
                line_start = len(out)
                if end < n:
                    i = end + 1
                    continue
            else:
                while out and out[-1] in " \t":
                    out.pop()
            i = end
            continue
        out.append(char)
        if char not in " \t\r":
            code_on_line = True
        i += 1
    return "".join(out)


def title_name(path, lines):
    for line in lines[:3]:
        match = TITLE.match(line.strip())
        if match:
            name = re.split(r"[:;]", match.group(1))[0].strip()
            if name and len(name) <= 35:
                return name
            break
    return path.stem.replace("_", " ").replace("-", " ")


def blank_lines(lines):
    """Blank line only: below config, above section, above last return.

    (Below the title is the header's job.) Every other blank line goes.
    """
    lines = [line for line in lines if line.strip()]
    if not lines:
        return lines
    before = set()
    for index, line in enumerate(lines):
        if index and SECTION.match(line):
            before.add(index)
    returns = [i for i, line in enumerate(lines) if re.match(r"^return\b", line)]
    if returns and returns[-1] and not SECTION.match(lines[returns[-1] - 1]):
        before.add(returns[-1])
    for index, line in enumerate(lines):
        if not re.match(r"^local (?:CONFIG|config)\s*=", line):
            continue
        depth = 0
        end = index
        for end in range(index, len(lines)):
            depth += lines[end].count("{") - lines[end].count("}")
            if depth <= 0:
                break
        following = end + 1
        if following < len(lines) and not SECTION.match(lines[following]):
            before.add(following)
    out = []
    for index, line in enumerate(lines):
        if index in before and out and out[-1].strip():
            out.append("")
        out.append(line)
    return out


def normalize(path, source):
    lines = source.split("\n")
    name = title_name(path, lines)
    body = strip_comments(source).split("\n")
    directives = []
    rest = []
    seen_code = False
    for line in body:
        stripped = line.strip()
        if not seen_code and stripped.startswith("-- [["):
            continue
        if not seen_code and stripped.startswith("--!"):
            if stripped not in directives:
                directives.append(stripped)
            continue
        if stripped:
            seen_code = True
        rest.append(line)
    if "--!optimize 2" not in directives:
        directives.insert(0, "--!optimize 2")
    directives.sort(key=lambda d: 0 if d.startswith("--!optimize") else 1)
    while rest and not rest[0].strip():
        rest.pop(0)
    collapsed = blank_lines([line.rstrip() for line in rest])
    header = [f"-- [[ {name} ]]"] + directives + [""]
    return "\n".join(header + collapsed) + "\n"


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
    changed = []
    for path in files:
        source = path.read_text()
        formatted = normalize(path, source)
        if formatted != source:
            changed.append(path)
            if args.in_place:
                path.write_text(formatted)
    if not args.in_place and changed:
        for path in changed:
            print(f"formatter: {path.relative_to(ROOT)} is not formatted "
                  "(title/directives/comments)", file=sys.stderr)
        return 1
    base = [binary, "--verify"]
    config = RESOURCES / "stylua.toml"
    if config.exists():
        base += ["--config-path", str(config)]
    if not args.in_place:
        base.append("--check")
    batches = [files[i:i + 200] for i in range(0, len(files), 200)]

    def fingerprint():
        return [hashlib.sha256(path.read_bytes()).digest() for path in files]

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
