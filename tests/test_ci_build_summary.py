"""scripts/ci-build-summary.py on bitbake output. The log excerpts are from real CI runs."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "scripts/ci-build-summary.py"
GOOD = """\
Parsing recipes...WARNING: /w/yocto/meta/core-image-medtech.bb: No SSH key found
WARNING: No SSH key found
Initialising tasks...Sstate summary: Wanted 1714 Local 1678 Mirrors 0 Missed 36 Current 5 (97% match, 97% complete)
NOTE: Tasks Summary: Attempted 3820 tasks of which 3521 didn't need to be rerun and all succeeded.
"""
FAILED = """\
ERROR: tensorflow-lite-2.14.0-r0 do_configure: ExecutionError('/w/run.do_configure.42626', 1, None, None)
ERROR: Logfile of failure stored in: /w/tmp/work/cortexa57-poky-linux/tensorflow-lite/2.14.0/temp/log.do_configure.42626
Log data follows:
| DEBUG: Executing shell function do_configure
| CMake Error: Failed to clone repository
NOTE: recipe tensorflow-lite-2.14.0-r0: task do_configure: Failed
ERROR: Task (/w/tensorflow-lite_2.14.0.bb:do_configure) failed with exit code '1'
NOTE: Tasks Summary: Attempted 1409 tasks of which 1379 didn't need to be rerun and 1 failed.
"""


class BuildSummary(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.build = self.root / "yocto/build"
        self.build.mkdir(parents=True)

    def add_image(self, image, log, seconds, manifest, size=2_000_000):
        (self.build / f"{image}.log").write_text(log)
        stats = self.build / f"tmp/buildstats/{seconds}"
        (stats / f"{image}-1.0-r0").mkdir(parents=True)
        (stats / "build_stats").write_text(f"Elapsed time: {seconds}.00 seconds \n")
        (stats / f"{image}-1.0-r0/do_rootfs").write_text("Elapsed time: 38.20 seconds\n")
        deploy = self.build / "tmp/deploy/images/qemuarm64"
        deploy.mkdir(parents=True, exist_ok=True)
        (deploy / f"{image}-qemuarm64.rootfs.ext4").write_bytes(b"0" * size)
        (deploy / f"{image}-qemuarm64.rootfs.manifest").write_text(manifest)

    def summary(self, status, *images):
        command = [sys.executable, SCRIPT, "--title", "QEMU", "--machine", "qemuarm64", "--image-ext", "ext4"]
        command += ["--build-dir", self.build, "--job-status", status, "--baseline", self.root / "base"]
        command += ["--save-baseline", self.root / "base-new", *(f"{image}={image}.log" for image in images)]
        return subprocess.run(command, capture_output=True, text=True, check=True).stdout

    def test_each_image_is_reported_on_its_own(self):
        self.add_image("image", GOOD, 146, "a all 1\n")
        self.add_image("image-dev", GOOD.replace("97% match", "98% match"), 60, "a all 1\n")
        out = self.summary("success", "image", "image-dev")
        self.assertIn("| `image` | ✅ built | 2m 26s | 97% | 2.0 MB |", out)
        self.assertIn("| `image-dev` | ✅ built | 1m 00s | 98% | 2.0 MB |", out)
        self.assertIn("| 38 | image-dev-1.0-r0 | do_rootfs |", out)
        self.assertIn("Tasks executed: 1; restored from sstate (setscene): 0", out)
        self.assertNotIn("<details>", out)

    def test_repeated_warnings_are_counted_once(self):
        self.add_image("image", GOOD, 146, "a all 1\n")
        self.assertIn("| 2 | No SSH key found |", self.summary("success", "image"))

    def test_changes_against_the_saved_main_build(self):
        self.add_image("image", GOOD, 146, "a all 1\nb all 1\nsame all 1\n")
        self.summary("success", "image")
        (self.root / "base-new").rename(self.root / "base")
        self.add_image("image", GOOD, 147, "a all 2\nc all 1\nsame all 1\n", size=3_500_000)
        out = self.summary("success", "image")
        self.assertIn("3.5 MB (+1.5 MB)", out)
        for row in ("| a | 1 | 2 |", "| b | 1 | removed |", "| c | not installed | 1 |"):
            self.assertIn(row, out)
        self.assertNotIn("| same |", out)

    def test_failed_task_shows_its_log(self):
        (self.build / "image.log").write_text(FAILED)
        out = self.summary("failure", "image")
        self.assertIn("| `image` | ❌ not built |", out)
        self.assertIn("**tensorflow-lite** `do_configure`", out)
        self.assertIn("\nCMake Error: Failed to clone repository\n", out)
        self.assertFalse((self.root / "base-new").exists())

    def test_parse_error_without_a_task_log(self):
        (self.build / "preflight.log").write_text("ERROR: ParseError at /w/x.bb:3: unparsed line\n")
        self.assertIn("ParseError at /w/x.bb:3", self.summary("failure", "image"))

    def test_failure_after_the_build(self):
        self.add_image("image", GOOD, 146, "a all 1\n")
        self.assertIn("failed after the images were built", self.summary("failure", "image"))


if __name__ == "__main__":
    unittest.main()
