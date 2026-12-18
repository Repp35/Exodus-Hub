"""Audit every Exodus profile, including authored and packaged startup."""
from pathlib import Path
import argparse
import subprocess
import sys
import os
import shutil
ROOT=Path(__file__).resolve().parents[2]
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--hub',default='all',help='Compatibility selector; validation always covers every integration')
    parser.add_argument('--require-tools',action='store_true')
    args=parser.parse_args()
    if args.require_tools:
        for variable,binary in [('LUAU_BIN','luau'),('LUAU_COMPILE_BIN','luau-compile'),('LUAU_ANALYZE_BIN','luau-analyze'),('LUAU_AST_BIN','luau-ast')]:
            if not shutil.which(os.environ.get(variable,binary)): parser.error(f'Required tool missing: {binary}')
    return subprocess.run([sys.executable,'-m','unittest','discover','-v','-s',str(ROOT/'indeed/tests'),'-p','test_*.py']).returncode
if __name__=='__main__': raise SystemExit(main())
