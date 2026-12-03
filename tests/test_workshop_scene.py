import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location(
    "workshop_scene", Path(__file__).resolve().parents[1] / "assets/workshop_scene.py")
workshop_scene = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(workshop_scene)


class WorkshopSceneTests(unittest.TestCase):
    def make_item(self, root, scene):
        item = root / "123"
        item.mkdir()
        (item / "project.json").write_text(json.dumps({"type": "scene", "file": "scene.json"}))
        files = {"scene.json": json.dumps(scene).encode(), "fonts/a.ttf": b"font"}
        (item / "scene.pkg").write_bytes(workshop_scene.write_pkg("PKGV0023", files))
        return item

    def test_pkg_round_trip(self):
        files = {"scene.json": b"{}", "materials/x.json": b"\x00\x01"}
        self.assertEqual(workshop_scene.read_pkg(workshop_scene.write_pkg("PKGV0023", files)), ("PKGV0023", files))

    def test_text_layers_hidden_and_scripts_dropped(self):
        scene = {"objects": [
            {"name": "Clock", "text": {"value": "12:34", "script": "update()"}, "visible": {"user": "time", "value": True}},
            {"name": "Sky", "image": "sky.json"},
        ]}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            item = self.make_item(root, scene)
            copy = workshop_scene.sanitized(item, root / "cache")
            self.assertNotEqual(copy, item)
            _, files = workshop_scene.read_pkg((copy / "scene.pkg").read_bytes())
            clock, sky = json.loads(files["scene.json"])["objects"]
            self.assertEqual(clock, {"name": "Clock", "text": {"value": "12:34"}, "visible": False})
            self.assertEqual(sky, {"name": "Sky", "image": "sky.json"})
            self.assertEqual(files["fonts/a.ttf"], b"font")
            self.assertEqual(json.loads(workshop_scene.read_pkg((item / "scene.pkg").read_bytes())[1]["scene.json"]), scene)

    def test_overlay_describes_visible_text_in_world_space(self):
        scene = {"objects": [
            {"id": 1, "name": "Group", "origin": "100 200 0", "scale": {"user": "size", "value": "1 1 1"},
             "visible": {"user": {"name": "place", "condition": "2"}, "value": False}},
            {"id": 2, "name": "Clock", "parent": 1, "origin": "10 -20 0", "pointsize": 36, "font": "fonts/a.ttf",
             "horizontalalign": "right", "color": {"user": "tint", "value": "1 1 1"},
             "text": {"value": "12:34", "script": "export function update(value) { return value; }",
                      "scriptproperties": {"use24h": {"user": "h24", "value": False}}}},
            {"id": 3, "name": "Hidden", "parent": 1, "visible": False, "text": "x"},
        ]}
        item = {"general": {"properties": {"size": {"value": 0.5}, "place": {"value": "2"},
                                           "tint": {"value": "1 0 0"}, "h24": {"value": True}}}}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            described = workshop_scene.overlay(scene, item, {"fonts/a.ttf": b"font"}, root, root / "copy",
                                               root / "fonts", root)
            (clock,) = described["layers"]
            self.assertEqual((clock["x"], clock["y"], clock["sx"]), (105, 190, 0.5))  # slider scale applies to every axis
            self.assertEqual((clock["pixelSize"], clock["halign"], clock["color"]), (150, "right", [1, 0, 0]))
            self.assertEqual(clock["properties"], {"use24h": True})
            self.assertEqual(clock["fontFile"], str(root / "copy/fonts/a.ttf"))
            self.assertEqual((root / "fonts/a.ttf").read_bytes(), b"font")
            self.assertNotIn("export", clock["script"])

    def test_scene_without_text_is_used_as_is(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            item = self.make_item(root, {"objects": [{"name": "Sky", "image": "sky.json"}]})
            self.assertEqual(workshop_scene.sanitized(item, root / "cache"), item)


if __name__ == "__main__":
    unittest.main()
