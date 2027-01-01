import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import call, patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_rust_rollback as rollback


class RollbackTests(unittest.TestCase):
    def setUp(self):
        for stream in ("stdout", "stderr"):
            self.enterContext(patch.object(sys, stream, io.StringIO()))

    def test_one_snapshot_and_two_clean_builds(self):
        source = io.BytesIO()
        with zipfile.ZipFile(source, "w") as archive:
            archive.writestr("Makefile", "check:\n")
        roots = []

        def build(args, **kwargs):
            self.assertIn("--network=none", args)
            self.assertIn("--pull=never", args)
            self.assertIn("--timeout=3600", args)
            root = Path(args[args.index("-v") + 1].split(":")[0])
            self.assertEqual(root.joinpath("Makefile").read_text(), "check:\n")
            self.assertFalse(any(path.exists() for path in roots))
            self.assertFalse(root.joinpath("dist").exists())
            root.joinpath("dist").mkdir()
            root.joinpath("Makefile").write_text("changed")
            roots.append(root)
            if len(roots) == 1:
                self.assertEqual(args[-4:], ["localhost/verified-dns-server:rust-runtime",
                                             "make", "-j2", "pulse-rust-runtime-check"])
            else:
                self.assertEqual(args[-4:], ["localhost/verified-dns-server:latest", "make", "-j2", "check"])
            return subprocess.CompletedProcess(args, 0, stdout="ok")

        with patch.object(sys, "argv", ["check_rust_rollback.py"]), \
                patch.object(subprocess, "check_output", side_effect=["abc\n", source.getvalue()]) as git, \
                patch.object(subprocess, "run", side_effect=build), \
                patch.object(rollback, "check_runtime") as check:
            self.assertEqual(rollback.main(), 0)
        self.assertEqual(git.call_args.args[0], ["git", "archive", "--format=zip", "abc"])
        self.assertEqual(check.call_args_list, [call(roots[0], "ok", True), call(roots[1], "ok", False)])
        self.assertFalse(any(path.exists() for path in roots))

    def test_rollback_cannot_hide_a_failed_experiment(self):
        for error in (subprocess.CalledProcessError(2, "make"), OSError("podman"), ValueError("nm")):
            with self.subTest(error=error), patch.object(rollback, "run_build", side_effect=[error, None]) as run:
                self.assertFalse(rollback.rehearse(b"commit", False))
                self.assertEqual(run.call_args_list, [call(b"commit", True), call(b"commit", False)])
                self.assertIn("Rust experiment failed", sys.stderr.getvalue())
                self.assertIn("Pulse C rollback passed", sys.stdout.getvalue())

    def test_failed_release_fails_the_whole_run(self):
        for first in (None, ValueError("rust")):
            with patch.object(rollback, "run_build", side_effect=[first, ValueError("pulse")]):
                self.assertFalse(rollback.rehearse(b"commit", False))
                self.assertIn("Pulse C rollback failed", sys.stderr.getvalue())

    def test_nonzero_exit_prevents_a_pass_even_with_a_success_message(self):
        source = io.BytesIO()
        with zipfile.ZipFile(source, "w") as archive:
            archive.writestr("Makefile", "check:\n")
        failed = subprocess.CompletedProcess(["podman"], 125, stdout="Runtime dependency checks passed.\n")
        with patch.object(subprocess, "run", return_value=failed), patch.object(rollback, "check_runtime") as check:
            with self.assertRaises(subprocess.CalledProcessError):
                rollback.run_build(source.getvalue(), True)
            check.assert_not_called()

    def test_pulse_only_does_not_require_rust(self):
        with patch.object(rollback, "run_build") as run:
            self.assertTrue(rollback.rehearse(b"commit", True))
            run.assert_called_once_with(b"commit", False)

    def test_require_the_guarded_c_provider_and_all_seven_tests(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / "migration").mkdir()
            (work / "migration/toolchain.lock").write_text("FSTAR_VERSION=test\n")
            paths = [f"dist/pulse-test/runtime/{name}-smoke" for name in rollback.BINS]
            log = "Runtime dependency checks passed.\n" + "\n".join(paths)
            certs = " shell/msquic_loopback_cert.pem shell/msquic_loopback_key.pem"
            log = log.replace("/stream-smoke", "/stream-smoke" + certs)
            with patch.object(subprocess, "check_output", return_value="ab T symbol\n") as nm, \
                    patch.object(rollback, "check_symbols") as check:
                rollback.check_runtime(work, log, False)
                self.assertEqual(nm.call_args_list, [call(["nm", "-a", "--defined-only", work / name], text=True)
                                                     for name in paths])
                self.assertEqual(check.call_args_list, [call({"symbol"}, guarded=True, rust=False)] * 7)
                for path in paths:
                    with self.subTest(path=path), self.assertRaisesRegex(ValueError, "test command"):
                        rollback.check_runtime(work, log.replace(path, "other"), False)
            with patch.object(subprocess, "check_output", return_value="ab T ism_rust_pending_fragment\n"):
                with self.assertRaisesRegex(ValueError, "contains Rust"):
                    rollback.check_runtime(work, log, False)


if __name__ == "__main__":
    unittest.main()
