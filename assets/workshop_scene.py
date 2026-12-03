"""Copy of a Workshop scene with every text layer hidden and its script removed.

The renderer leaks RAM and VRAM each time a scripted text layer (clock, date) changes, until
the session is OOM-killed (2026-12-03). Steam's folder stays untouched and is re-copied when
Steam updates it. The stripped layers are described in caelestia-text.json so the shell can
draw them itself (modules/background/WorkshopText.qml).
Usage: workshop_scene.py <steam item folder> <caelestia cache dir>
"""

import json
import math
import re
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


# Wallpaper Engine renders text at 300 DPI: pixel size = pointsize * 300 / 72 (matches the stored layer sizes).
POINT_PX = 300 / 72


def numbers(value, count):
    parts = [float(x) for x in str(value).split()] if value is not None else []
    if len(parts) == 1:  # a slider bound to a vector (e.g. clock size) applies to every axis
        parts *= count
    return (parts + [0.0] * count)[:count]


def overlay(scene, item, files, source, target, fonts, assets):
    """Describe each visible text layer so the shell can draw it instead of the leaking renderer."""
    props = {k: v.get("value") for k, v in item.get("general", {}).get("properties", {}).items() if isinstance(v, dict)}

    def resolve(value):
        """Plain value of a field that may be bound to a user property."""
        if isinstance(value, dict) and "user" in value:
            user = value["user"]
            if isinstance(user, dict):  # {"name": prop, "condition": "2"}: true when the combo matches
                return str(props.get(user.get("name"))) == str(user.get("condition"))
            return props.get(user, value.get("value"))
        return value.get("value") if isinstance(value, dict) and "value" in value else value

    objects = {o.get("id"): o for o in scene.get("objects", [])}
    placed = {}

    def place(o):
        """World anchor, scale, z-rotation and visibility after composing every parent."""
        key = id(o)
        if key not in placed:
            ox, oy, _ = numbers(resolve(o.get("origin")), 3)
            sx, sy, _ = numbers(resolve(o.get("scale", "1 1 1")), 3)
            angle = numbers(resolve(o.get("angles")), 3)[2]
            visible = bool(resolve(o.get("visible", True)))
            parent = objects.get(o.get("parent"))
            if parent is not None and parent is not o:
                px, py, psx, psy, pa, pv = place(parent)
                lx, ly = ox * psx, oy * psy
                ox = px + lx * math.cos(pa) - ly * math.sin(pa)
                oy = py + lx * math.sin(pa) + ly * math.cos(pa)
                sx, sy, angle, visible = sx * psx, sy * psy, angle + pa, visible and pv
            placed[key] = (ox, oy, sx, sy, angle, visible)
        return placed[key]

    general = scene.get("general", {})
    projection = general.get("orthogonalprojection") or {}
    layers = []
    for o in scene.get("objects", []):
        if "text" not in o:
            continue
        x, y, sx, sy, angle, visible = place(o)
        if not visible:
            continue
        text = o["text"] if isinstance(o["text"], dict) else {"value": o["text"]}
        font = str(o.get("font", ""))
        layer = {
            "x": x, "y": y, "sx": sx, "sy": sy, "rotation": -math.degrees(angle),
            "pixelSize": max(1, round(float(resolve(o.get("pointsize", 32))) * POINT_PX)),
            "halign": resolve(o.get("horizontalalign")) or "center",
            "valign": resolve(o.get("verticalalign")) or "center",
            "color": numbers(resolve(o.get("color")) or "1 1 1", 3),
            "alpha": float(resolve(o.get("alpha", 1)) if resolve(o.get("alpha", 1)) is not None else 1),
            "text": str(resolve(text.get("value")) or ""),
            "family": font.removeprefix("systemfont_") if font.startswith("systemfont_") else "",
            "fontFile": "",
            "script": "",
            "properties": {k: resolve(v) for k, v in (text.get("scriptproperties") or {}).items()},
        }
        blob = files.get(font)
        for base in (source, assets):
            if blob is None and font and (base / font).is_file():
                blob = (base / font).read_bytes()
        if blob:
            # Written into the staging copy, referenced at the path it will have once renamed.
            fonts.mkdir(parents=True, exist_ok=True)
            (fonts / Path(font).name).write_bytes(blob)
            layer["fontFile"] = str(target / fonts.name / Path(font).name)
        if text.get("script"):
            # SceneScript is an ES module: drop the exports and hand back its entry points.
            body = re.sub(r"^(\s*)export\s+", r"\1", text["script"], flags=re.M)
            layer["script"] = ("(function (createScriptProperties) {\n" + body + "\n;return {"
                               "update: typeof update === 'function' ? update : null, "
                               "media: typeof mediaPropertiesChanged === 'function' ? mediaPropertiesChanged : null};\n})")
        layers.append(layer)
    return {"width": float(projection.get("width") or 1920), "height": float(projection.get("height") or 1080),
            "layers": layers}


def strip_text(scene):
    """Hide every text layer and drop its script; returns how many layers were touched."""
    texts = [o for o in scene.get("objects", []) if "text" in o]
    for layer in texts:
        layer["visible"] = False
        if isinstance(layer["text"], dict):
            layer["text"].pop("script", None)
            layer["text"].pop("scriptproperties", None)
    return len(texts)


def sanitized(source, cache, assets=Path()):
    item = json.loads((source / "project.json").read_text(encoding="utf-8-sig"))
    if str(item.get("type", "")).lower() != "scene":
        return source
    loose = source / item["file"]
    content = loose if loose.is_file() else source / "scene.pkg"
    info = content.stat()
    stamp = f"v4 {content.name} {info.st_size} {info.st_mtime_ns}"  # bump the version when the copy format changes
    target = cache / "workshop-scenes" / source.name
    if (target / ".source-stamp").is_file() and (target / ".source-stamp").read_text() == stamp:
        return target

    if content is loose:
        version, files = None, {item["file"]: loose.read_bytes()}
    else:
        version, files = read_pkg(content.read_bytes())
    scene = json.loads(files[item["file"]])
    if not any("text" in o for o in scene.get("objects", [])):
        return source

    staging = target.with_name(target.name + ".tmp")
    shutil.rmtree(staging, ignore_errors=True)
    staging.parent.mkdir(parents=True, exist_ok=True)
    # Reflinks on btrfs: the multi-GB textures cost no extra space.
    subprocess.run(["cp", "-r", "--reflink=auto", str(source), str(staging)], check=True)
    described = overlay(scene, item, files, source, target, staging / "caelestia-fonts", assets)
    strip_text(scene)
    files[item["file"]] = json.dumps(scene, ensure_ascii=False).encode()
    (staging / content.name).write_bytes(files[item["file"]] if version is None else write_pkg(version, files))
    (staging / "caelestia-text.json").write_text(json.dumps(described, ensure_ascii=False))
    (staging / ".source-stamp").write_text(stamp)
    shutil.rmtree(target, ignore_errors=True)
    staging.rename(target)
    return target


if __name__ == "__main__":
    print(sanitized(Path(sys.argv[1]), Path(sys.argv[2])))
