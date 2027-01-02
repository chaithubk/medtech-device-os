"""scripts/update-services.py on copies of the real recipes, with stub GitHub answers."""
import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "scripts/update-services.py"
spec = importlib.util.spec_from_file_location("update_services", SCRIPT)
us = importlib.util.module_from_spec(spec)
spec.loader.exec_module(us)

NEW_REV, CONTRACT_REV = "a" * 40, "c" * 40


class UpdateServices(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.layer = Path(temp.name)
        self.recipes = {s: f"recipes-services/{s}/{s}_1.0.bb" for s in us.SERVICES}
        for recipe in [*self.recipes.values(), us.CONTRACT_RECIPE]:
            (self.layer / recipe).parent.mkdir(parents=True)
            shutil.copy(us.LAYER / recipe, self.layer / recipe)
        self.before = self.read_all()
        self.owner = us.source(self.before[us.CONTRACT_RECIPE]).split("/")[0]
        self.tags = {s: "v" + us.pinned(self.before[r], "PV") for s, r in self.recipes.items()}
        self.contract = us.pinned(self.before[us.CONTRACT_RECIPE], "VITALS_CONTRACT_VERSION")
        self.new_contract = self.contract  # pinned by a service at NEW_REV

    def read_all(self):
        return {str(p.relative_to(self.layer)): p.read_text() for p in self.layer.rglob("*.bb")}

    def fetch(self, path):
        self.assertTrue(path.startswith(f"repos/{self.owner}/medtech-"), path)
        if "docker-compose.yml" in path:
            return "".join(f"    image: ghcr.io/{self.owner}/{s}:{t}  # cd-managed\n" for s, t in self.tags.items())
        if "/commits/" in path:
            return json.dumps({"sha": NEW_REV})
        tag = self.new_contract if path.endswith(NEW_REV) else self.contract
        return json.dumps({"tag": tag, "commit_sha": CONTRACT_REV})

    def update(self):
        return us.update(self.layer, self.fetch)

    def test_current_recipes_stay_unchanged(self):
        self.assertEqual(self.update(), [])
        self.assertEqual(self.read_all(), self.before)

    def test_moves_only_the_service_that_is_behind(self):
        self.tags["medtech-edge-analytics"] = "v99.0.0"
        changes = self.update()
        recipe = self.recipes["medtech-edge-analytics"]
        after = self.read_all()
        self.assertEqual(us.pinned(after[recipe], "PV"), "99.0.0")
        self.assertEqual(us.pinned(after[recipe], "SRCREV"), NEW_REV)
        self.assertEqual([r for r in after if after[r] != self.before[r]], [recipe])
        self.assertEqual(us.title(changes), "chore(deps): bump edge 99.0.0")
        self.assertIn("medtech-edge-analytics/releases/tag/v99.0.0", us.body(changes))

    def test_contract_follows_the_services(self):
        self.tags["medtech-clinician-ui"] = "v99.0.0"
        self.new_contract = "v98.0.0"
        changes = self.update()
        text = self.read_all()[us.CONTRACT_RECIPE]
        self.assertEqual(us.pinned(text, "PV"), "98.0.0")
        self.assertEqual(us.pinned(text, "VITALS_CONTRACT_VERSION"), "v98.0.0")
        self.assertEqual(us.pinned(text, "SRCREV"), CONTRACT_REV)
        self.assertEqual(us.title(changes), "chore(deps): bump ui 99.0.0")
        self.assertIn("`medtech-telemetry-contract`", us.body(changes))

    def test_owner_comes_from_the_recipes(self):
        for recipe in self.before:
            path = self.layer / recipe
            path.write_text(path.read_text().replace(f"github.com/{self.owner}/", "github.com/new-owner/"))
        self.owner = "new-owner"
        self.tags["medtech-edge-analytics"] = "v99.0.0"
        self.assertIn("https://github.com/new-owner/medtech-edge-analytics/", us.body(self.update()))

    def test_never_moves_back(self):
        self.tags = dict.fromkeys(self.tags, "v0.0.1")
        self.assertEqual(self.update(), [])

    def test_compares_versions_as_numbers(self):
        self.assertGreater(us.parse("v2.10.0"), us.parse("2.9.0"))

    def test_rejects_a_tag_that_is_not_a_release(self):
        for tag in ("latest", "v3.0.0-rc.1"):
            self.tags["medtech-vitals-publisher"] = tag
            with self.subTest(tag), self.assertRaises(SystemExit):
                self.update()
        self.assertEqual(self.read_all(), self.before)


if __name__ == "__main__":
    unittest.main()
