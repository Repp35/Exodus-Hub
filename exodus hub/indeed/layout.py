# [[ layout ]]

# imports
from pathlib import Path

# state
GENERATED_DATA = {"ui/icon_paths"}

# helpers
def is_module(relative):
    parts = Path(relative).parts
    if not parts or not parts[-1].endswith(".luau"):
        return False
    stem = parts[-1][:-len(".luau")]
    if "/".join(parts)[:-len(".luau")] in GENERATED_DATA:
        return False
    if len(parts) == 1:
        return stem in ("loader", "access")
    if parts[0] == "games":
        return len(parts) >= 2
    if len(parts) == 2:
        return parts[0] in ("core", "ui", "universal")
    if len(parts) == 3 and parts[0] == "ui":
        return parts[1] in ("components", "native")
    return False
def module_files(root):
    root = Path(root)
    modules = {}
    for path in sorted(root.rglob("*.luau")):
        relative = path.relative_to(root)
        if is_module(relative):
            modules[relative.with_suffix("").as_posix()] = path
    return modules
