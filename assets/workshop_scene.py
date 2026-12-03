"""Copy of a Workshop scene with every text layer hidden and its script removed.

The renderer leaks RAM and VRAM each time a scripted text layer (clock, date) changes, until
the session is OOM-killed (2026-12-03). Steam's folder stays untouched and is re-copied when
Steam updates it. Usage: workshop_scene.py <steam item folder> <caelestia cache dir>
"""

import json
import shutil
import struct
import subprocess
import sys
from pathlib import Path


def read_pkg(data):
    """scene.pkg: len-prefixed version, entry count, (name, offset, size) entries, then the data."""
    pos = 0

    def u32():
        nonlocal pos
        pos += 4
        return struct.unpack_from("<I", data, pos - 4)[0]

    def string():
        nonlocal pos
        size = u32()
        pos += size
        return data[pos - size:pos].decode()

    version = string()
    entries = [(string(), u32(), u32()) for _ in range(u32())]
    return version, {name: data[pos + offset:pos + offset + size] for name, offset, size in entries}


def write_pkg(version, files):
    def string(s):
        raw = s.encode()
        return struct.pack("<I", len(raw)) + raw

    header, body = [string(version), struct.pack("<I", len(files))], []
    offset = 0
    for name, blob in files.items():
        header.append(string(name) + struct.pack("<II", offset, len(blob)))
        body.append(blob)
        offset += len(blob)
    return b"".join(header + body)


def strip_text(scene):
    """Hide every text layer and drop its script; returns how many layers were touched."""
    texts = [o for o in scene.get("objects", []) if "text" in o]
    for layer in texts:
        layer["visible"] = False
        if isinstance(layer["text"], dict):
            layer["text"].pop("script", None)
            layer["text"].pop("scriptproperties", None)
    return len(texts)


def sanitized(source, cache):
    item = json.loads((source / "project.json").read_text(encoding="utf-8-sig"))
    if str(item.get("type", "")).lower() != "scene":
        return source
    loose = source / item["file"]
    content = loose if loose.is_file() else source / "scene.pkg"
    info = content.stat()
    stamp = f"{content.name} {info.st_size} {info.st_mtime_ns}"
    target = cache / "workshop-scenes" / source.name
    if (target / ".source-stamp").is_file() and (target / ".source-stamp").read_text() == stamp:
        return target

    if content is loose:
        version, files = None, {item["file"]: loose.read_bytes()}
    else:
        version, files = read_pkg(content.read_bytes())
    scene = json.loads(files[item["file"]])
    if not strip_text(scene):
        return source
    files[item["file"]] = json.dumps(scene, ensure_ascii=False).encode()

    staging = target.with_name(target.name + ".tmp")
    shutil.rmtree(staging, ignore_errors=True)
    staging.parent.mkdir(parents=True, exist_ok=True)
    # Reflinks on btrfs: the multi-GB textures cost no extra space.
    subprocess.run(["cp", "-r", "--reflink=auto", str(source), str(staging)], check=True)
    (staging / content.name).write_bytes(files[item["file"]] if version is None else write_pkg(version, files))
    (staging / ".source-stamp").write_text(stamp)
    shutil.rmtree(target, ignore_errors=True)
    staging.rename(target)
    return target


if __name__ == "__main__":
    print(sanitized(Path(sys.argv[1]), Path(sys.argv[2])))
