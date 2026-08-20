#!/usr/bin/env python3
import importlib.util
import os
import pathlib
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


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    raise SystemExit(0 if result.wasSuccessful() else 1)
