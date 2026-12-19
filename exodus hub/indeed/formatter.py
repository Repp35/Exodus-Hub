# [[ formatter ]]

# imports
from pathlib import Path
import argparse
import ast
import io
import tokenize
import hashlib
import os
import re
import shutil
import subprocess
import sys

# state
RESOURCES = Path(__file__).resolve().parent / "formatting" / "resources"
SECTION = re.compile(r"^(\s*)-- ([^\W\d_][\w-]*)\s*$", re.UNICODE)

# helpers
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
        candidates = list(path.rglob("*.luau")) + list(path.rglob("*.py")) if path.is_dir() else [path]
        for candidate in candidates:
            if candidate.suffix in (".luau", ".py"):
                files.add(candidate.resolve())
    return sorted(files)
def strip_comments(source):
    out = []
    i, n = 0, len(source)
    line_start = 0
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
            section = None if code_on_line else SECTION.match(comment)
            if comment.startswith("--!"):
                out.append(comment.rstrip())
                code_on_line = True
            elif section:
                indent = "".join(out[line_start:]) if out[line_start:] else ""
                del out[line_start:]
                out.append(indent + "-- " + section.group(2).lower())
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
def title_name(path):
    return path.stem
def blank_lines(lines):
    lines = [line for line in lines if line.strip()]
    if not lines:
        return lines
    before = set()
    for index, line in enumerate(lines):
        if index and SECTION.match(line) and not lines[index - 1].rstrip().endswith("{"):
            before.add(index)
    returns = [i for i, line in enumerate(lines) if re.match(r"^return\b", line)]
    if returns and returns[-1] and not SECTION.match(lines[returns[-1] - 1]):
        before.add(returns[-1])
    for index, line in enumerate(lines):
        if not re.match(r"^local config\s*=", line):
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
def rename_config(source):

# config
    segments = []
    i, n = 0, len(source)
    start = 0
    while i < n:
        char = source[i]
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
            segments.append((True, source[start:i]))
            segments.append((False, source[i:end]))
            i = start = end
            continue
        long = re.match(r"(--)?\[(=*)\[", source[i:])
        if long or source.startswith("--", i):
            if long:
                close = "]" + long.group(2) + "]"
                end = source.find(close, i)
                end = n if end < 0 else end + len(close)
            else:
                end = source.find("\n", i)
                end = n if end < 0 else end
            segments.append((True, source[start:i]))
            segments.append((False, source[i:end]))
            i = start = end
            continue
        i += 1
    segments.append((True, source[start:]))
    code = "".join(text for is_code, text in segments if is_code)
    if not re.search(r"\blocal CONFIG\b", code):
        return source
    shadowed = re.search(r"(?<![\w.:])config\b", code)
    if shadowed and re.search(r"\bexternalConfig\b", code):
        return source
    out = []
    for is_code, text in segments:
        if is_code:
            if shadowed:
                text = re.sub(r"(?<![\w.:])config\b", "externalConfig", text)
            text = re.sub(r"\bCONFIG\b", "config", text)
        out.append(text)
    return "".join(out)

# structure
def _depth_delta(line):
    code = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
    code = re.sub(r"'(?:\\.|[^'\\])*'", "''", code)
    opens = len(re.findall(r"\b(?:function|if|for|while|do)\b", code)) + code.count("{") + code.count("(")
    closes = len(re.findall(r"\bend\b", code)) + code.count("}") + code.count(")")
    return opens - closes
def _config_block(lines):
    for index, line in enumerate(lines):
        if re.match(r"^local config\s*=", line):
            depth = 0
            for end in range(index, len(lines)):
                depth += lines[end].count("{") - lines[end].count("}")
                if depth <= 0:
                    return index, end
            return index, len(lines) - 1
    return None
def _value_type(value):
    value = value.strip().rstrip(",")
    if value.startswith(('"', "'")):
        return "string"
    if re.match(r"^-?[\d.]", value):
        return "number"
    if value in ("true", "false"):
        return "boolean"
    if value.startswith("{"):
        return "table"
    return "value"
def _config_parts(block):
    if len(block) == 1:
        inner = re.match(r"^local config\s*=\s*\{(.*)\}\s*$", block[0])
        if not inner or not inner.group(1).strip():
            return block
        fields = [part.strip() for part in inner.group(1).split(",") if part.strip()]
        block = ["local config = {"] + ["  " + field + "," for field in fields] + ["}"]
    if len(block) < 3:
        return block
    fields = []
    index = 1
    while index < len(block) - 1:
        if SECTION.match(block[index]):
            index += 1
            continue
        depth = 0
        start = index
        while index < len(block) - 1:
            depth += block[index].count("{") - block[index].count("}")
            index += 1
            if depth <= 0:
                break
        fields.append(block[start:index])
    types = []
    for field in fields:
        match = re.match(r"^\s*[\w\[\]\"']+\s*=\s*(.*)$", field[0])
        types.append(_value_type(match.group(1)) if match else "value")
    if len(set(types)) < 2:
        return block
    order = []
    for kind in types:
        if kind not in order:
            order.append(kind)
    out = [block[0]]
    for kind in order:
        out.append("  -- " + kind)
        for field, field_type in zip(fields, types):
            if field_type == kind:
                out.extend(field)
    out.append(block[-1])
    return out
def organize(lines):
    lines = [line for line in lines if line.strip()]
    lines = [
        line
        for index, line in enumerate(lines)
        if not (index and SECTION.match(line) and line[0].isspace() and lines[index - 1].rstrip().endswith(("=", ",", "(", "{")))
    ]
    found = _config_block(lines)
    if found:
        start, end = found
        block = _config_parts(lines[start:end + 1])
        section = start - 1 if start and SECTION.match(lines[start - 1]) else None
        rest = lines[:section if section is not None else start] + lines[end + 1:]
        insert = 0
        depth = 0
        seen_local = False
        for index, line in enumerate(rest):
            if depth == 0 and SECTION.match(line):
                if seen_local:
                    break
                insert = index + 1
                continue
            if depth == 0 and not re.match(r"^local\b", line):
                break
            if depth == 0 and re.match(r"^local function\b", line):
                break
            seen_local = True
            depth += _depth_delta(line)
            if depth <= 0:
                depth = 0
                insert = index + 1
        moved = (["-- config"] if section is None else [lines[section]]) + block
        lines = rest[:insert] + moved + rest[insert:]
    out = []
    depth = 0
    category = None
    sectioned = False
    for line in lines:
        if depth == 0 and line.strip() and not line[0].isspace():
            if SECTION.match(line):
                sectioned = True
                category = None
                out.append(line)
                continue
            if re.match(r"^local config\s*=", line):
                kind = "config"
            elif re.match(r"^(?:local function|function)\b", line):
                kind = "helpers"
            elif re.match(r"^return\b", line):
                kind = "module"
            elif re.match(r"^local\b", line):
                kind = "state"
            else:
                kind = "code"
            if kind != category and not sectioned:
                out.append("-- " + kind)
            if kind != category:
                sectioned = False
            category = kind
        out.append(line)
        depth = max(0, depth + _depth_delta(line))
    return out
def normalize(path, source):
    lines = source.split("\n")
    name = title_name(path)
    body = strip_comments(rename_config(source)).split("\n")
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
    collapsed = blank_lines(organize([line.rstrip() for line in rest]))
    header = [f"-- [[ {name} ]]"] + directives + [""]
    return "\n".join(header + collapsed) + "\n"

# state
PY_SECTION = re.compile(r"^(\s*)# ([^\W\d_][\w-]*)\s*$", re.UNICODE)

# helpers
def normalize_py(path, source):
    lines = source.split("\n")
    shebang = []
    if lines and lines[0].startswith("#!"):
        shebang = [lines.pop(0)]
        source = "\n".join(lines)
    tree = ast.parse(source)
    drop = set()
    replace = {}
    for node in ast.walk(tree):
        if not isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        if not node.body or not isinstance(node.body[0], ast.Expr):
            continue
        value = node.body[0].value
        if not (isinstance(value, ast.Constant) and isinstance(value.value, str)):
            continue
        first, last = node.body[0].lineno, node.body[0].end_lineno
        if len(node.body) == 1 and not isinstance(node, ast.Module):
            indent = " " * node.body[0].col_offset
            replace[first] = indent + "pass"
            drop.update(range(first + 1, last + 1))
        else:
            drop.update(range(first, last + 1))
    comments = {}
    for token in tokenize.generate_tokens(io.StringIO(source).readline):
        if token.type == tokenize.COMMENT:
            comments[token.start[0]] = token
    out = []
    for number, line in enumerate(lines, 1):
        if number in drop:
            continue
        if number in replace:
            out.append(replace[number])
            continue
        token = comments.get(number)
        if token:
            section = PY_SECTION.match(token.string)
            code = line[:token.start[1]].rstrip()
            if section and not code.strip():
                out.append(code + "# " + section.group(2).lower())
                continue
            if token.string.startswith("# noqa"):
                out.append(line.rstrip())
                continue
            if not code.strip():
                continue
            line = code
        out.append(line.rstrip())
    body = [line for line in out if line.strip()]
    if body and body[0].strip() == f"# [[ {path.stem} ]]":
        body.pop(0)
    result = shebang + [f"# [[ {path.stem} ]]", ""]
    category = None
    sectioned = False
    for line in body:
        if line and not line[0].isspace():
            if PY_SECTION.match(line):
                sectioned = True
                category = None
                if result[-1].strip():
                    result.append("")
                result.append(line)
                continue
            if re.match(r"^(?:import|from)\b", line):
                kind = "imports"
            elif re.match(r"^(?:def|async def)\b", line):
                kind = "helpers"
            elif re.match(r"^class\b", line):
                kind = "code"
            elif re.match(r"^[A-Za-z_]\w*\s*=", line):
                kind = "state"
            else:
                kind = "code"
            if kind != category and not sectioned:
                if result[-1].strip():
                    result.append("")
                result.append("# " + kind)
            if kind != category:
                sectioned = False
            category = kind
        result.append(line)
    return "\n".join(result) + "\n"
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--in-place", action="store_true")
    parser.add_argument("paths", nargs="*", type=Path, default=[Path.cwd()])
    args = parser.parse_args()
    files = collect(args.paths)
    if not files:
        print("formatter: no Luau or Python files in the given paths, nothing to do")
        return 0
    binary = find_binary()
    if not binary:
        print("formatter: StyLua not found (set STYLUA_BIN, put stylua on PATH, "
              f"or restore {RESOURCES / 'stylua-linux-x86_64'})", file=sys.stderr)
        return 2
    changed = []
    for path in files:
        source = path.read_text()
        formatted = normalize_py(path, source) if path.suffix == ".py" else normalize(path, source)
        if formatted != source:
            changed.append(path)
            if args.in_place:
                path.write_text(formatted)
    if not args.in_place and changed:
        for path in changed:
            print(f"formatter: {path} is not formatted "
                  "(title/directives/comments)", file=sys.stderr)
        return 1
    base = [binary, "--verify"]
    config = RESOURCES / "stylua.toml"
    if config.exists():
        base += ["--config-path", str(config)]
    if not args.in_place:
        base.append("--check")
    luau = [path for path in files if path.suffix == ".luau"]
    batches = [luau[i:i + 200] for i in range(0, len(luau), 200)]
    def fingerprint():
        return [hashlib.sha256(path.read_bytes()).digest() for path in luau]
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

# code
if __name__ == "__main__":
    raise SystemExit(main())
