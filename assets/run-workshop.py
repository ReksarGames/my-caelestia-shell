"""Apply the shared playback rate to a runtime copy of the Workshop profile."""
import os
import sys
import tempfile
from pathlib import Path

import tomlkit

from workshop_scene import sanitized

binary, action, profile, rate, fullscreen = sys.argv[1:]
fps = int(rate)
if not 1 <= fps <= 144:
    raise ValueError("Workshop FPS must be between 1 and 144")
config = tomlkit.parse(Path(profile).read_text())
if fullscreen not in ("keep", "pause"):
    raise ValueError("Invalid fullscreen rule")
config.setdefault("rules", tomlkit.table())["fullscreen"] = fullscreen
renderer = config["renderer"]
renderer.update(fps=fps, max_fps=fps)
if action not in ("run", "switch"):
    raise ValueError("Invalid playback action")

# Render a copy with clocks and other text layers stripped: they leak memory every minute.
renderer["source"] = str(sanitized(Path(renderer["source"]), Path(renderer["cache_path"]).parent,
                                   Path(renderer["assets_path"])))

# The running daemon opens this path itself when a switch arrives over IPC.
directory = Path(os.environ["XDG_RUNTIME_DIR"]) / "caelestia-workshop"
directory.mkdir(mode=0o700, exist_ok=True)
target = directory / Path(profile).name
# The shell draws the stripped text layers from this file (modules/background/WorkshopText.qml).
text = Path(renderer["source"]) / "caelestia-text.json"
overlay = target.with_suffix(".text.json")
if text.is_file():
    overlay.write_bytes(text.read_bytes())
else:
    overlay.unlink(missing_ok=True)
with tempfile.NamedTemporaryFile(dir=directory, delete=False) as out:
    out.write(tomlkit.dumps(config).encode())
os.replace(out.name, target)
# Die with the shell: an orphaned daemon keeps instance.lock and blocks the next shell's renderer.
import ctypes, signal
shell_pid = os.getppid()
ctypes.CDLL(None, use_errno=True).prctl(1, signal.SIGTERM)  # PR_SET_PDEATHSIG, survives execv
if os.getppid() != shell_pid:  # shell died before prctl took effect
    sys.exit(1)
command = [binary, action, "--config", str(target)]
if action == "run":
    # Own cgroup with a memory cap: a leaking scene gets killed alone instead of taking
    # the whole Hyprland session down with it. The scope execs in place, so the shell keeps the PID.
    command = ["systemd-run", "--user", "--scope", "--quiet", "--collect",
               "-p", "MemoryMax=2G", "-p", "MemorySwapMax=1G", *command]
os.execvp(command[0], command)
