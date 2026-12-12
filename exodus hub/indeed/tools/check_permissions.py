"""Verify internal API permissions using the same engine as the loader."""
from pathlib import Path
import argparse
import os
import shutil
import sys
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'indeed/checks'))
from runtime_api import smoke

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    profiles = ['universal'] + [p.parent.name for p in sorted((ROOT / 'hubs').glob('*/hub.json'))]
    parser.add_argument('--hub', default='all', choices=['all', *profiles])
    args = parser.parse_args()
    binary = os.environ.get('LUAU_BIN') or shutil.which('luau')
    if not binary:
        raise SystemExit('Luau required to verify the active internal permission policy')
    for ident in profiles if args.hub == 'all' else [args.hub]:
        smoke(binary, hub_id=ident)
    print('Permission policy and API dependencies OK')
    return 0

if __name__ == '__main__': raise SystemExit(main())
