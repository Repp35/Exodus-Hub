"""Minify Luau using binding locations from its own parser, then verify its AST."""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess
import tempfile

IDENT = re.compile(rb'[A-Za-z_][A-Za-z_0-9]*')
NUMBER = re.compile(rb'(?:0[xX][0-9a-fA-F_]+(?:\.[0-9a-fA-F_]*)?(?:[pP][+-]?[0-9_]+)?|0[bB][01_]+|(?:[0-9][0-9_]*(?:\.[0-9_]*)?|\.[0-9][0-9_]*)(?:[eE][+-]?[0-9_]+)?)')
LONG = re.compile(rb'\[(=*)\[')
OPS = (b'...', b'..=', b'//=', b'==', b'~=', b'<=', b'>=', b'+=', b'-=', b'*=', b'/=', b'%=', b'^=', b'..', b'//', b'::', b'->')
KEYWORDS = set('and break continue do else elseif end export false for function if in local nil not or repeat return then true type typeof until while'.split())
_CACHE = {}
_AST_CACHE = {}

def ast(source):
    cached = _AST_CACHE.get(source)
    if cached is not None:
        return cached
    binary = os.environ.get('LUAU_AST_BIN') or shutil.which('luau-ast')
    if not binary:
        raise RuntimeError('Luau AST parser required (LUAU_AST_BIN or luau-ast)')
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / 'source.luau'
        path.write_text(source)
        result = subprocess.run([binary, str(path)], capture_output=True, text=True, timeout=30)
    if result.returncode:
        raise ValueError(result.stderr or result.stdout)
    tree = json.loads(result.stdout)['root']
    if len(_AST_CACHE) < 512:
        _AST_CACHE[source] = tree
    return tree

def walk(value):
    if isinstance(value, dict):
        yield value
        for item in value.values():
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)

def position(location):
    return tuple(map(int, re.findall(r'\d+', location)))

def locals_of(tree):
    keys = {(v['location'], v['name']) for v in walk(tree) if v.get('type') == 'AstLocal'}
    return {key: index for index, key in enumerate(sorted(keys, key=lambda k: (position(k[0]), k[1])))}

def normalized(tree):
    symbols = locals_of(tree)
    def convert(value):
        if isinstance(value, list): return [convert(item) for item in value]
        if not isinstance(value, dict): return value
        if value.get('type') == 'AstLocal':
            return {'type': 'AstLocal', 'symbol': symbols[(value['location'], value['name'])], 'luauType': convert(value.get('luauType')), 'isConst': value.get('isConst')}
        return {key: convert(item) for key, item in value.items() if key != 'location' and not key.endswith('Location') and key not in ('debugname', 'commentLocations')}
    return convert(tree)

def tokens(data):
    index, length = 0, len(data)
    while index < length:
        start = index
        if data[index] in b' \r\n\t\v\f': index += 1; continue
        comment = data.startswith(b'--', index)
        if comment: index += 2
        opening = LONG.match(data, index)
        if opening:
            end = data.find(b']' + opening[1] + b']', opening.end())
            if end < 0: raise ValueError('Unterminated long string/comment')
            index = end + len(opening[1]) + 2
            yield start, index, 'comment' if comment else 'string', data[start:index]
            continue
        if comment:
            end = data.find(b'\n', index)
            index = length if end < 0 else end
            yield start, index, 'comment', data[start:index]
            continue
        if data[index] in (34, 39, 96):
            quote = data[index]; index += 1
            while index < length:
                char = data[index]; index += 1
                if char == 92: index += 1
                elif char == quote: break
            yield start, index, 'string', data[start:index]
            continue
        match = IDENT.match(data, index)
        if match:
            index = match.end(); yield start, index, 'id', match[0]; continue
        match = NUMBER.match(data, index)
        if match:
            index = match.end(); yield start, index, 'number', match[0]; continue
        op = next((op for op in OPS if data.startswith(op, index)), data[index:index+1])
        index += len(op)
        yield start, index, 'op', op

def minify(source):
    if source in _CACHE: return _CACHE[source]
    tree = ast(source)
    data = source.encode('utf-8')
    # Interpolation nests full Luau expressions (and other interpolated strings).
    # Preserve it until the lexer models nested expression boundaries. Never
    # rename only some references to a binding inside an interpolated token.
    if any(node.get('type') == 'AstExprInterpString' for node in walk(tree)):
        _CACHE[source] = source
        return source
    stream = list(tokens(data))
    reserved = KEYWORDS | {text.decode() for _, _, kind, text in stream if kind == 'id'}
    offsets = [0]
    for match in re.finditer(b'\n', data): offsets.append(match.end())
    def span(location):
        a,b,c,d = position(location)
        return offsets[a]+b, offsets[c]+d
    symbols, replacements, serial = {}, {}, 0
    alphabet = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
    def short(index):
        name = ''
        while True:
            name = alphabet[index % 52] + name
            index = index // 52 - 1
            if index < 0: return name
    for (location, name), _ in sorted(locals_of(tree).items(), key=lambda item: item[1]):
        start,end = span(location)
        if data[start:end] != name.encode(): continue # implicit self has no declaration token
        while short(serial) in reserved: serial += 1
        candidate = short(serial); serial += 1
        symbols[(location,name)] = candidate.encode()
        replacements[(start,end)] = candidate.encode()
    for node in walk(tree):
        if node.get('type') == 'AstExprLocal':
            binding = node['local']
            key = binding['location'], binding['name']
            if key in symbols: replacements[span(node['location'])] = symbols[key]
    output, directives, previous, previous_kind = [], [], b'', ''
    for start,end,kind,text in stream:
        if kind == 'comment':
            if not output and re.fullmatch(rb'--!(?:optimize\s+[0-9]+|native|strict|nonstrict|nocheck)\s*', text): directives.append(text.strip())
            continue
        text = replacements.get((start,end), text)
        boundary = previous[-1:] + text[:1]
        separate = (previous_kind in ('id','number') and kind in ('id','number')
                    or previous_kind == 'number' and text.startswith(b'.')
                    or previous.endswith(b'.') and kind == 'number'
                    or boundary in OPS or boundary in (b'--',b'[['))
        if previous and separate: output.append(b' ')
        output.append(text)
        previous, previous_kind = text, kind
    result = (b'\n'.join(dict.fromkeys(directives)) + (b'\n' if directives else b'') + b''.join(output)).decode('utf-8') + '\n'
    if normalized(tree) != normalized(ast(result)):
        raise ValueError('Minification changed Luau syntax or binding resolution')
    _CACHE[source] = result
    return result
