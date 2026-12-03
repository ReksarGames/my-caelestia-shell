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

    def test_scene_without_text_is_used_as_is(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            item = self.make_item(root, {"objects": [{"name": "Sky", "image": "sky.json"}]})
            self.assertEqual(workshop_scene.sanitized(item, root / "cache"), item)


if __name__ == "__main__":
    unittest.main()
