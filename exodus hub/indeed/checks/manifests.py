from pathlib import Path
import re
import sys
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'indeed/tools'))
from build_hub_catalog import discover
PATTERN = r'\{\s*name\s*=\s*"(\w+)",\s*path\s*=\s*"([^"]+)"(?:,\s*hash\s*=\s*"[a-f0-9]+")?\s*\}'
def common(): return re.findall(PATTERN, (ROOT / 'core/catalog.luau').read_text())
def hub_profiles():
    return {profile['id']: profile for profile in discover(ROOT)}

def hub_entries(profile):
    return [(entry['name'], entry['path']) for entry in profile['modules']]

def all_entries():
    return common() + [entry for profile in hub_profiles().values() for entry in hub_entries(profile)]

def manifest(universal=True, hub_id="universal"):
    return list(dict(common() + ([] if universal else hub_entries(hub_profiles()[hub_id]))).items())

def source_for(name, path):
    source = (ROOT / path).read_text()
    starts = list(re.finditer(r'local __part_(\w+)\s*=\s*\(function\(\)', source))
    if not starts: return source
    for i, match in enumerate(starts):
        if match[1] == name:
            end = starts[i+1].start() if i+1 < len(starts) else source.rfind('return {')
            part = source[match.end():end]
            import textwrap
            return textwrap.dedent(part[:part.rfind('end)()')]).strip() + '\n'
    raise ValueError(f'{path}: missing API facet {name}')
