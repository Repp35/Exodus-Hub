"""The one definition of the new hub layout.

Build, validate and formatter all ask this module which .luau files are
part of the hub, so they can never disagree. Anything outside the new
structure is legacy left in the repo until it is deleted (the push that
landed the reform could not delete files): hubs/ whole, old core/
subfolders and core/catalog.luau, old ui/ files (toolkit, interface,
runtime, startup, appearance, actions, input_mode, primitives,
controllers/, navigation/, assets/, old components/), universal/
presentation/, indeed/ tooling and dist/. Legacy is ignored completely:
not bundled, not validated, not formatted.

New structure (paths relative to the hub root):
  loader.luau, access.luau   flat, only these two
  core/*.luau                flat, allowlist below (no subfolders)
  ui/*.luau                  flat, allowlist below
  ui/components/*.luau       allowlist below
  ui/native/*.luau           allowlist below
  universal/*.luau           flat, allowlist below (no presentation/)
  games/**/*.luau            recursive, open: a new game file or folder
                             needs no change here

The flat folders use exact allowlists because legacy files sit at the
same level as new ones, so structure alone cannot tell them apart.
Adding a module to core/, ui/ or universal/ means adding its name
below in the same commit; games/ is the open extension point.
"""
from pathlib import Path

FLAT = {
    "core": {"bootstrap", "character", "config", "diagnostics", "env",
             "lifetime", "pages", "registry", "scheduler", "services",
             "session"},
    "ui": {"blur", "floating", "header", "icons", "kit", "localization",
           "logo", "modal", "motion", "notify", "pages", "spec", "state",
           "theme", "window"},
    "universal": {"anti_afk", "autojump", "camera", "dumper", "fly", "fov",
                  "fullbright", "gravity", "infinite_zoom", "infinitejump",
                  "init", "invisicam", "jump_power", "no_fog", "noclip",
                  "property", "runtime", "servers", "shift_lock", "speed"},
}
UI_SUB = {
    "components": {"color", "display", "dropdown", "input", "keybind",
                   "mini", "selection", "slider", "toggle"},
    "native": {"ability", "mouse_lock"},
}


def is_module(relative):
    """True when a hub-relative path is a module of the new structure."""
    parts = Path(relative).parts
    if not parts or not parts[-1].endswith(".luau"):
        return False
    stem = parts[-1][:-len(".luau")]
    if len(parts) == 1:
        return stem in ("loader", "access")
    if parts[0] == "games":
        return len(parts) >= 2
    if len(parts) == 2:
        return stem in FLAT.get(parts[0], set())
    if len(parts) == 3 and parts[0] == "ui":
        return stem in UI_SUB.get(parts[1], set())
    return False


def module_files(root):
    """All module sources of the new structure, sorted. id -> Path."""
    root = Path(root)
    modules = {}
    for path in sorted(root.rglob("*.luau")):
        relative = path.relative_to(root)
        if is_module(relative):
            modules[relative.with_suffix("").as_posix()] = path
    return modules
