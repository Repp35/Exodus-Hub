# [[ module_layout ]]

# imports
from pathlib import Path

# helpers
def is_module(path, relative):
    parts = Path(relative).parts
    if not parts or not parts[-1].endswith(".luau"):
        return False
    if len(parts) == 1:
        return True
    if parts[0] not in ("core", "ui", "universal", "games"):
        return False
    head = path.read_text(encoding="utf-8", errors="ignore")[:200]
    return "--!generated" not in head
def module_files(root):
    root = Path(root)
    modules = {}
    for path in sorted(root.rglob("*.luau")):
        relative = path.relative_to(root)
        if is_module(path, relative):
            modules[relative.with_suffix("").as_posix()] = path
    return modules
