"""scripts/update-layers.py on copies of the real lock files, with stub remotes."""
import importlib.util
import shutil
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "scripts/update-layers.py"
spec = importlib.util.spec_from_file_location("update_layers", SCRIPT)
ul = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ul)

TAG_OBJECT, NEW = "b" * 40, "a" * 40


class UpdateLayers(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.yocto = Path(temp.name)
        for lock in ul.LOCKS:
            shutil.copy(ul.YOCTO / lock, self.yocto / lock)
        self.before = self.read_all()
        pins = [m.groupdict() for text in self.before.values() for m in ul.LAYER.finditer(text)]
        self.heads = {p["url"]: p["commit"] for p in pins}
        self.poky = next(p["url"] for p in pins if p["name"] == "poky")
        self.pi = next(p["url"] for p in pins if p["name"] == "meta-raspberrypi")
        # 5.0.9 sorts after 5.0.22 as text, and a release candidate is not a release.
        self.tags = {
            "refs/tags/yocto-5.0.9": TAG_OBJECT,
            "refs/tags/yocto-5.0.22": TAG_OBJECT,
            "refs/tags/yocto-5.0.22^{}": self.heads[self.poky],
            "refs/tags/yocto-5.0.99.rc1": TAG_OBJECT,
        }

    def read_all(self):
        return {lock: (self.yocto / lock).read_text() for lock in ul.LOCKS}

    def refs(self, url, pattern):
        return self.tags if "refs/tags/" in pattern else {pattern: self.heads[url]}

    def test_current_pins_stay_unchanged(self):
        self.assertEqual(ul.update(self.yocto, self.refs), [])
        self.assertEqual(self.read_all(), self.before)

    def test_poky_moves_to_the_commit_of_a_new_point_release(self):
        self.tags |= {"refs/tags/yocto-5.0.23": TAG_OBJECT, "refs/tags/yocto-5.0.23^{}": NEW}
        changes = ul.update(self.yocto, self.refs)
        old = self.heads[self.poky]
        self.assertEqual(self.read_all()["layers.lock"], self.before["layers.lock"].replace(old, NEW))
        self.assertIn("| `yocto-5.0.23` |", ul.body(changes))

    def test_other_layers_follow_their_branch(self):
        old, self.heads[self.pi] = self.heads[self.pi], NEW
        changes = ul.update(self.yocto, self.refs)
        after = self.read_all()
        self.assertEqual(after["layers.lock"], self.before["layers.lock"])
        self.assertEqual(after[ul.LOCKS[1]], self.before[ul.LOCKS[1]].replace(old, NEW))
        self.assertIn(f"https://github.com/agherzan/meta-raspberrypi/compare/{old}...{NEW}", ul.body(changes))


if __name__ == "__main__":
    unittest.main()
