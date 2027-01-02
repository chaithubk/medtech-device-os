"""Host ports and device reuse of scripts/download-and-run-qemu.sh and run-qemu.sh, with stub qemu and curl."""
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
while [[ "$1" != -o ]]; do url="$1"; shift; done
echo "$url" >> "$STUB/curl.log"
case "$url" in
  *bundle.tar.gz) cp "$STUB/a-bundle.tar.gz" "$2" ;;
  */SHA256SUMS) cp "$STUB/SHA256SUMS" "$2" ;;
  *) cat > "$2" <<'EOF'
{"tag_name": "v1", "assets": [
  {"name": "a-bundle.tar.gz", "browser_download_url": "https://x/a-bundle.tar.gz"},
  {"name": "SHA256SUMS", "browser_download_url": "https://x/SHA256SUMS"}]}
EOF
  ;;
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
        self.publish()

    def publish(self):
        subprocess.run("tar -czf a-bundle.tar.gz Image test.ext4 && sha256sum a-bundle.tar.gz > SHA256SUMS",
                       shell=True, cwd=self.root, check=True)

    def bundle_downloads(self):
        return (self.root / "curl.log").read_text().count("bundle.tar.gz")

    def run_script(self, script, *args, busy="", **env):
        return subprocess.run(
            ["bash", str(script), *args], cwd=self.root, capture_output=True, text=True,
            env={**{k: v for k, v in os.environ.items() if k != "MEDTECH_UI_HOST_PORT"},
                 "PATH": f"{self.root}:{os.environ['PATH']}", "STUB": str(self.root), "BUSY": busy, **env})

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

    def test_second_run_reuses_the_download_and_the_device(self):
        rootfs = self.root / "qemu-release/extracted/test.ext4"
        self.download()
        rootfs.write_text("with key")
        self.assertIn("Starting the existing device", self.download().stdout)
        self.assertEqual((rootfs.read_text(), self.bundle_downloads()), ("with key", 1))
        self.download("--fresh")
        self.assertEqual((rootfs.read_text(), self.bundle_downloads()), ("x", 1))

    def test_damaged_download_is_fetched_again_and_the_device_stays(self):
        self.download()
        (self.root / "qemu-release/extracted/test.ext4").write_text("with key")
        (self.root / "qemu-release/a-bundle.tar.gz").write_text("partial")
        self.assertEqual(self.download().returncode, 0)
        self.assertEqual(self.bundle_downloads(), 2)
        self.assertEqual((self.root / "qemu-release/extracted/test.ext4").read_text(), "with key")

    def test_new_release_starts_a_new_device(self):
        self.download()
        (self.root / "test.ext4").write_text("v2")
        self.publish()
        self.download()
        self.assertEqual((self.root / "qemu-release/extracted/test.ext4").read_text(), "v2")

    def test_failed_run_keeps_the_device(self):
        self.download()
        (self.root / "curl").write_text("#!/bin/bash\nexit 22\n")
        self.assertEqual(self.download().returncode, 1)
        self.assertTrue((self.root / "qemu-release/extracted/test.ext4").exists())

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
