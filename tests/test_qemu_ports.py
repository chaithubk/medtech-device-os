"""Host port selection of scripts/download-and-run-qemu.sh and run-qemu.sh, with stub qemu and curl."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).parents[1] / "scripts"
# Fails like QEMU for a port in $BUSY; otherwise prints its arguments.
QEMU = """#!/bin/bash
for port in $BUSY; do
  if [[ "$*" == *"127.0.0.1:$port-:"* ]]; then
    echo "qemu-system-aarch64: Could not set up host forwarding rule 'tcp:127.0.0.1:$port'" >&2
    exit 1
  fi
done
echo "QEMU $*"
"""
CURL = """#!/bin/bash
echo called >> "$STUB/curl.log"
while [[ "$1" != -o ]]; do url="$1"; shift; done
case "$url" in
  *bundle.tar.gz) tar -czf "$2" -C "$STUB" Image test.ext4 ;;
  *) echo '{"tag_name": "v1", "browser_download_url": "https://x/a-bundle.tar.gz"}' > "$2" ;;
esac
"""


class HostPorts(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for name, text in {"qemu-system-aarch64": QEMU, "curl": CURL}.items():
            (self.root / name).write_text(text)
            (self.root / name).chmod(0o755)
        for name in ("Image", "test.ext4"):
            (self.root / name).write_text("x")
        # Without jq the script parses the metadata with grep, which the stub JSON fits.
        for tool in ("bash", "env", "dirname", "basename", "realpath", "mkdir", "rm", "git", "grep", "sed",
                     "sha256sum", "tar", "gzip", "find", "head", "sort", "cut", "cat", "ls"):
            path = subprocess.run(["which", tool], capture_output=True, text=True, check=True).stdout.strip()
            (self.root / tool).symlink_to(path)

    def run_script(self, script, *args, busy="", **env):
        return subprocess.run(
            ["bash", str(script), *args], cwd=self.root, capture_output=True, text=True,
            env={**{k: v for k, v in os.environ.items() if k != "MEDTECH_UI_HOST_PORT"},
                 "PATH": str(self.root), "STUB": str(self.root), "BUSY": busy, **env})

    def download(self, *args, **kwargs):
        return self.run_script(SCRIPTS / "download-and-run-qemu.sh", "--repo", "o/r", *args, **kwargs)

    def assert_ports(self, result, ssh, dashboard):
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"hostfwd=tcp:127.0.0.1:{ssh}-:22,hostfwd=tcp:127.0.0.1:{dashboard}-:8080", result.stdout)
        self.assertIn(f"-p {ssh} medadmin@localhost", result.stdout)
        self.assertIn(f"http://localhost:{dashboard}/", result.stdout)

    def test_defaults(self):
        self.assert_ports(self.download(), 2222, 8080)

    def test_busy_defaults_fall_back_and_say_so(self):
        result = self.download(busy="2222 8080 8081")
        self.assert_ports(result, 2223, 8082)
        self.assertIn("8080 (dashboard) is already in use; using 8082", result.stderr)

    def test_chosen_ports(self):
        self.assert_ports(self.download("--ssh-port", "2300", MEDTECH_UI_HOST_PORT="9000"), 2300, 9000)

    def test_busy_chosen_port_stops_before_the_download(self):
        for args, env in (((), {"MEDTECH_UI_HOST_PORT": "9000"}), (("--ssh-port", "9000"), {})):
            result = self.download(*args, busy="9000", **env)
            self.assertEqual(result.returncode, 1)
            self.assertIn("9000", result.stderr)
            self.assertFalse((self.root / "curl.log").exists())

    def test_invalid_port(self):
        for port in ("0", "70000", "http"):
            self.assertIn("Invalid", self.download(MEDTECH_UI_HOST_PORT=port).stderr)

    def test_no_free_port(self):
        result = self.download(busy=" ".join(map(str, range(8080, 8091))))
        self.assertEqual(result.returncode, 1)
        self.assertIn("8080-8090", result.stderr)

    def test_run_qemu_falls_back(self):
        (self.root / "scripts").mkdir()
        script = self.root / "scripts/run-qemu.sh"
        script.write_text((SCRIPTS / "run-qemu.sh").read_text())
        deploy = self.root / "yocto/build/tmp/deploy/images/qemuarm64"
        deploy.mkdir(parents=True)
        (deploy / "Image").write_text("x")
        (deploy / "core-image-medtech-qemuarm64.rootfs.ext4").write_text("x")
        self.assert_ports(self.run_script(script, busy="2222 8080"), 2223, 8081)


if __name__ == "__main__":
    unittest.main()
