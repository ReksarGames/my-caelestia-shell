"""Apply the shared playback rate to a runtime copy of the Workshop profile."""
import os
import sys
import tempfile
from pathlib import Path

import tomlkit

binary, action, profile, rate, fullscreen = sys.argv[1:]
fps = int(rate)
if not 1 <= fps <= 144:
    raise ValueError("Workshop FPS must be between 1 and 144")
config = tomlkit.parse(Path(profile).read_text())
if fullscreen not in ("keep", "pause"):
    raise ValueError("Invalid fullscreen rule")
config.setdefault("rules", tomlkit.table())["fullscreen"] = fullscreen
config["renderer"].update(fps=fps, max_fps=fps)
if action not in ("run", "switch"):
    raise ValueError("Invalid playback action")
# The running daemon opens this path itself when a switch arrives over IPC.
directory = Path(os.environ["XDG_RUNTIME_DIR"]) / "caelestia-workshop"
directory.mkdir(mode=0o700, exist_ok=True)
target = directory / Path(profile).name
with tempfile.NamedTemporaryFile(dir=directory, delete=False) as out:
    out.write(tomlkit.dumps(config).encode())
os.replace(out.name, target)
os.execv(binary, [binary, action, "--config", str(target)])
