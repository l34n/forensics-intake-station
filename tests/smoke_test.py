#!/usr/bin/env python3
import importlib.util
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from typing import Any, cast

REPO = pathlib.Path(__file__).resolve().parents[1]


def load_module(name: str, path: pathlib.Path) -> types.ModuleType:
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class BrowseAppSmokeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.tmp.name)
        self.root = root / "browse"
        self.state = root / "state"
        (self.root / "caseA" / "fs1").mkdir(parents=True)
        (self.root / "caseA" / "fs1" / "hello.txt").write_text("hi\n")
        self.state.mkdir()
        (self.state / "caseA.json").write_text(
            '{"case_id":"caseA","image_path":"/tmp/disk.img","mounts":[{"mountpoint":"%s","status":"mounted"}]}'
            % ((self.root / "caseA" / "fs1").as_posix(),)
        )
        self.mod = load_module("browse_app_test", REPO / "web" / "browse_app.py")
        setattr(self.mod, "ROOT", self.root.resolve())
        setattr(self.mod, "STATE_DIR", self.state.resolve())

    def tearDown(self):
        self.tmp.cleanup()

    def test_safe_path_blocks_escape(self):
        with self.assertRaises(ValueError):
            self.mod.safe_path("/../../etc/passwd")

    def test_dir_listing_contains_card_and_file(self):
        html = self.mod.dir_listing(self.root / "caseA" / "fs1", "/caseA/fs1/")
        self.assertIn("Read-only forensic image browser", html)
        self.assertIn("caseA", html)
        self.assertIn("hello.txt", html)


class MaintenanceHelperSmokeTests(unittest.TestCase):
    def run_cmd(self, *args, **kwargs):
        return subprocess.run(args, cwd=REPO, text=True, capture_output=True, **kwargs)

    def test_hosts_helper_missing_file_fails_cleanly(self):
        env = os.environ.copy()
        env["HOSTS_FILE"] = str(REPO / ".local" / "definitely-missing-hosts.env")
        cp = self.run_cmd("bash", "-lc", "source ./deploy/hosts.sh; resolve_host_profile pv1", env=env)
        self.assertNotEqual(cp.returncode, 0)

    def test_deploy_script_requires_host(self):
        cp = self.run_cmd("bash", "./deploy/deploy.sh")
        self.assertNotEqual(cp.returncode, 0)
        self.assertIn("Usage:", cp.stderr)

    def test_refresh_script_requires_host(self):
        cp = self.run_cmd("bash", "./deploy/refresh-from-host.sh")
        self.assertNotEqual(cp.returncode, 0)
        self.assertIn("Usage:", cp.stderr)

    def test_archive_snapshots_creates_latest_link_and_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = pathlib.Path(tmp) / "live"
            archive = pathlib.Path(tmp) / "archive"
            src.mkdir()
            (src / "config.yaml").write_text("root_dir: /tmp\n")
            env = os.environ.copy()
            env["SNAPSHOT_SRC"] = str(src)
            env["ARCHIVE_ROOT"] = str(archive)
            env["STAMP"] = "20260820-123456"
            cp = self.run_cmd("bash", "./deploy/archive-live-snapshots.sh", env=env)
            self.assertEqual(cp.returncode, 0, cp.stderr)
            self.assertTrue((archive / "20260820-123456" / "config.yaml").exists())
            self.assertTrue((archive / "20260820-123456" / "manifest.json").exists())
            self.assertTrue((archive / "latest").exists())


class QueueRunnerSmokeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        self.script_dir = self.root / "scripts"
        self.script_dir.mkdir()
        (self.root / "web").mkdir()
        shutil.copy2(REPO / "scripts" / "common.sh", self.script_dir / "common.sh")
        shutil.copy2(REPO / "scripts" / "forensics-queue-runner.sh", self.script_dir / "forensics-queue-runner.sh")
        (self.script_dir / "start-image.sh").write_text(
            "#!/usr/bin/env bash\n"
            "set -euo pipefail\n"
            "printf 'started %s %s\\n' \"$1\" \"$2\" >> \"$START_LOG\"\n"
        )
        os.chmod(self.script_dir / "start-image.sh", 0o755)

        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        fake_systemctl = self.bin_dir / "systemctl"
        fake_systemctl.write_text(
            "#!/usr/bin/env bash\n"
            "if [[ \"${1:-}\" == \"list-units\" ]]; then\n"
            "  if [[ -n \"${FAKE_ACTIVE_UNIT:-}\" ]]; then\n"
            "    printf '%s loaded active running fake\\n' \"$FAKE_ACTIVE_UNIT\"\n"
            "  fi\n"
            "  exit 0\n"
            "fi\n"
            "exit 0\n"
        )
        os.chmod(fake_systemctl, 0o755)

        self.evidence_root = self.root / "evidence"
        self.runtime = self.root / "runtime"
        for path in [
            self.evidence_root / "incoming",
            self.evidence_root / "images",
            self.evidence_root / "logs",
            self.evidence_root / "manifests",
            self.evidence_root / "reports",
            self.evidence_root / "queue",
            self.evidence_root / "maps",
            self.evidence_root / "staging",
            self.evidence_root / "completed",
            self.evidence_root / "failed",
            self.runtime / "state",
            self.runtime / "queue",
            self.runtime / "locks",
        ]:
            path.mkdir(parents=True, exist_ok=True)

        self.config = self.root / "config.yaml"
        self.config.write_text(
            f"root_dir: {self.evidence_root}\n"
            "batch_id: batch-001\n"
            "hash_algo: sha256\n"
            "intake_prefix: DRIVE\n"
        )
        self.start_log = self.root / "start.log"
        self.queue_file = self.runtime / "queue" / "20260821-000000_case.json"
        self.queue_file.write_text(
            '{"case_id":"case-1","device":"/dev/sdb","queued_time":"2026-08-21T10:00:00-06:00","status":"queued"}'
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_queue_runner(self, **extra_env):
        env = os.environ.copy()
        env.update({
            "FORENSICS_CONFIG": str(self.config),
            "FORENSICS_RUNTIME_BASE": str(self.runtime),
            "PATH": f"{self.bin_dir}:{env['PATH']}",
            "START_LOG": str(self.start_log),
        })
        env.update(extra_env)
        return subprocess.run(
            ["bash", str(self.script_dir / "forensics-queue-runner.sh")],
            text=True,
            capture_output=True,
            cwd=self.script_dir,
            env=env,
        )

    def test_queue_runner_stays_busy_for_different_active_unit(self):
        cp = self.run_queue_runner(FAKE_ACTIVE_UNIT="forensics-image-other.service")
        self.assertEqual(cp.returncode, 0, cp.stderr)
        self.assertIn("busy active_unit=forensics-image-other.service", cp.stdout)
        self.assertTrue(self.queue_file.exists())
        self.assertFalse(self.start_log.exists())

    def test_queue_runner_dispatches_when_active_unit_is_self(self):
        cp = self.run_queue_runner(
            FAKE_ACTIVE_UNIT="forensics-image-case-1.service",
            FORENSICS_UNIT_NAME="forensics-image-case-1",
        )
        self.assertEqual(cp.returncode, 0, cp.stderr)
        self.assertIn("dispatched file=", cp.stdout)
        self.assertFalse(self.queue_file.exists())
        self.assertIn("started /dev/sdb case-1", self.start_log.read_text())


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    raise SystemExit(0 if result.wasSuccessful() else 1)
