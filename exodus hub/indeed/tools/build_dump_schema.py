"""Extract property metadata from a Roblox Full-API-Dump.json for offline capture."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('api_dump', type=Path)
    args = parser.parse_args()
    raw = args.api_dump.read_bytes()
    api = json.loads(raw)
    lines = [
        '-- [[ client snapshot property schema ]]', '--!optimize 2',
        '-- @modules dumperschema',
        '-- Generated from Roblox engine Full-API-Dump.json; includes hidden properties.',
        '-- https://github.com/MaximumADHD/Roblox-Client-Tracker/blob/roblox/Full-API-Dump.json',
        '-- sha256: ' + hashlib.sha256(raw).hexdigest(),
        'local Schema = {}', 'Schema.classes = {',
    ]
    for cls in sorted(api['Classes'], key=lambda item: item['Name']):
        properties = []
        for member in cls['Members']:
            if member['MemberType'] != 'Property':
                continue
            # Source containers travel exclusively as raw bytecode, never as text.
            if member['ValueType']['Name'] == 'ProtectedString':
                continue
            kind = member['ValueType']
            properties.append(':'.join([
                member['Name'], 'Ref' if kind['Category'] == 'Class' else
                'token' if kind['Category'] == 'Enum' else kind['Name'],
                '1' if member.get('Serialization', {}).get('CanSave') else '0',
            ]))
        lines.append('  [%s] = { %s, %s },' % (
            json.dumps(cls['Name']), json.dumps(cls['Superclass']),
            json.dumps(';'.join(properties))))
    lines.extend(['}', 'function Schema.setup() return true end',
                  'Schema.__contract = { provides = { "setup" }, data = { "classes" }, requires = {} }',
                  'return Schema', ''])
    target = ROOT / 'universal/dumper_schema.luau'
    target.write_text('\n'.join(lines))
    print(f'{len(api["Classes"])} classes -> {target}')


if __name__ == '__main__':
    main()
