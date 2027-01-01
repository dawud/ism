import hashlib
import io
import json
from pathlib import Path
import re
import sys
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_rust_ci as ci


SHA = "a" * 40
OK = {"status": "completed", "conclusion": "success"}
BASE = "dist/exploration-test/"
RUNTIME = BASE + "rust-runtime/"
LOCK = {"FSTAR_VERSION": "test", "FSTAR_COMMIT": "f", "KARAMEL_COMMIT": "k", "Z3_VERSION": "z"}
LOG = """Verified module: DNS.Migration.PulseShellBoundaryRef32
Verified module: DNS.Migration.PulseIngressRust
test tests::reference_and_value_match_capacity_rule ... ok
dist/exploration-test/pulse-rust/pulse-value-ffi-smoke
Rust and Pulse C matched on 1020 data calls and 51 FIN calls.
The Rust C interface matched every field and message byte.
The Rust stream interface passed the C shell tests.
dist/exploration-test/pulse-rust-stream/ingress-compare
Pulse ingress checks passed: 6208 cases.
dist/exploration-test/pulse-rust-stream/pending-compare
Pulse guarded ingress: 1475 fragment and descriptor checks passed
dist/exploration-test/pulse-rust-stream/guarded-rust
The guarded shell passed the combined ingress tests.
Runtime dependency checks passed.
Guarded ingress runtime tests passed. 133 comparisons.
Rust processed the live query of 35 bytes with one FIN.
"""


class RustEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.run_info = dict(OK, id=12, head_sha=SHA, event="workflow_dispatch", run_attempt=2,
                             path=".github/workflows/verify.yml", repository={"full_name": ci.REPO},
                             html_url="https://github.com/dawud/ism/actions/runs/12",
                             run_started_at="2026-12-31T12:00:00Z")
        self.jobs = [dict(OK, name=name, run_id=12, head_sha=SHA, started_at="2026-12-31T12:01:00Z",
                          steps=[dict(OK, name=step) for step in steps])
                     for name, steps in ci.JOBS.items()]
        self.artifact = dict(id=45, name="rust-runtime-" + SHA, expired=False, size_in_bytes=1000,
                             workflow_run={"id": 12, "head_sha": SHA}, created_at="2026-12-31T12:10:00Z")
        self.files = {BASE + ci.STREAM: b"stream"}
        for binary in ci.BINS:
            self.files[RUNTIME + binary + "-smoke"] = binary.encode()
        checksums = "".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n"
                            for name, data in self.files.items())
        self.reviewed = hashlib.sha256(b"stream").hexdigest()
        self.files[RUNTIME + "SHA256SUMS"] = checksums.encode()
        self.files[RUNTIME + "rustc.txt"] = b"host: x86_64-unknown-linux-gnu\n"
        self.files["rust-runtime.log"] = LOG.encode()
        tools = dict(lock=LOCK, fstar="commit=f", karamel="KaRaMeL version: k", selected_solver="z", c_target="x")
        self.files[BASE + "rust-stream-oracle/toolchain.json"] = json.dumps(tools).encode()
        for name in ("stream", "ingress", "table", "send", "worker", "response"):
            directory = "multiplexer" if name == "table" else name
            manifest = dict(provenance=tools, lock=LOCK, c_target="x", products={f"libism_pulse_{name}.a": "test"})
            path = BASE + f"rust-stream-oracle/pulse-{directory}/{name}-manifest.json"
            self.files[path] = json.dumps(manifest).encode()
        for module in ("ref32", "value"):
            self.files[BASE + f"pulse-rust/dns/migration_pulseshellboundary{module}.rs"] = b"pilot"
        for name in ("pulse-rust", "pulse-rust-stream"):
            self.files[BASE + name + "/rust-translation.log"] = b"ok"

    def archive(self):
        output = io.BytesIO()
        with zipfile.ZipFile(output, "w") as archive:
            for name, data in self.files.items():
                archive.writestr(name, data)
        return output.getvalue()

    def api(self, path, output=None):
        if path == "artifacts/45/zip":
            output.write(self.payload)
            return
        return {
            f"workflows/verify.yml/runs?head_sha={SHA}&per_page=100": {"workflow_runs": [self.run_info]},
            "runs/12": self.run_info,
            "runs/12/attempts/2/jobs?per_page=100": {"jobs": self.jobs},
            "runs/12/artifacts?per_page=100": {"artifacts": [self.artifact]},
        }[path]

    def test_job_and_step_names_match_the_workflow(self):
        workflow = (ci.ROOT / ".github/workflows/verify.yml").read_text()
        for name, steps in ci.JOBS.items():
            block = re.split(r"^  [\w-]+:$", workflow.split("    name: " + name + "\n")[1], flags=re.M)[0]
            for step in steps:
                self.assertIn("      - name: " + step + "\n", block)

    def test_review_uses_the_commit_and_the_download_digest(self):
        self.payload = self.archive()
        self.artifact["digest"] = "sha256:" + hashlib.sha256(self.payload).hexdigest()
        lock = "".join(f"{key}={value}\n" for key, value in LOCK.items())
        source = [SHA, lock, "PULSE_RUST_REVIEWED_SHA256 = " + self.reviewed]
        with patch.object(ci, "api", side_effect=self.api), \
                patch.object(ci.subprocess, "check_output", side_effect=source * 2) as git:
            report = ci.review(None)
            self.assertEqual(report["commit"], SHA)
            self.assertEqual(report["attempt"], 2)
            self.assertEqual(report["rust_archive"], 45)
            self.assertEqual(git.call_args.args[0][-1], SHA + ":Makefile")
            self.payload += b"changed"
            with self.assertRaisesRegex(ValueError, "archive digest"):
                ci.review(12)

    def test_no_run_does_not_count_as_success(self):
        with patch.object(ci, "api", side_effect=[{"workflow_runs": []}, {"state": "disabled_manually"}]), \
                patch.object(ci.subprocess, "check_output", return_value=SHA):
            with self.assertRaisesRegex(ValueError, "disabled_manually"):
                ci.review(None)

    def test_green_workflow_cannot_hide_bad_evidence(self):
        cases = [(self.run_info, "head_sha", "b" * 40), (self.run_info, "event", "push"),
                 (self.run_info, "path", "other.yml"), (self.run_info, "status", "in_progress"),
                 (self.jobs[-1], "conclusion", "skipped"), (self.jobs[0], "run_id", 9),
                 (self.jobs[1], "head_sha", "b" * 40), (self.artifact, "expired", True),
                 (self.artifact, "created_at", "2026-12-31T11:00:00Z"),
                 (self.artifact["workflow_run"], "id", 1), (self.artifact, "name", "rust-runtime-other")]
        cases.extend((step, "conclusion", "failure") for job in self.jobs for step in job["steps"])
        with patch.object(ci, "api", side_effect=self.api):
            for item, key, value in cases:
                with self.subTest(key=key, value=value), patch.dict(item, {key: value}):
                    with self.assertRaises(ValueError):
                        ci.check_run(self.run_info, SHA)
            self.jobs.pop()
            with self.assertRaisesRegex(ValueError, "Expected one"):
                ci.check_run(self.run_info, SHA)

    def test_require_the_rust_results_even_if_the_c_reference_passed(self):
        for name in ("pending-compare", "ingress-compare", "guarded-rust"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "test result"):
                ci.check_log(LOG.replace(name, "reference"), BASE)
        with self.assertRaisesRegex(ValueError, "failed test"):
            ci.check_log(LOG + "test result: FAILED", BASE)
        result = "Pulse ingress checks passed: 6208 cases."
        with self.assertRaisesRegex(ValueError, "test result"):
            ci.check_log(result + "\n" + LOG.replace(result, ""), BASE)

    def test_reject_other_toolchains_and_source_digests(self):
        with zipfile.ZipFile(io.BytesIO(self.archive())) as archive:
            with self.assertRaisesRegex(ValueError, "toolchain"):
                ci.check_archive(archive, dict(LOCK, FSTAR_COMMIT="other"), self.reviewed)
            with self.assertRaisesRegex(ValueError, "reviewed"):
                ci.check_archive(archive, LOCK, "0" * 64)

    def test_reject_mixed_manifests_and_translation_errors(self):
        path = BASE + "rust-stream-oracle/pulse-send/send-manifest.json"
        report = json.loads(self.files[path])
        report["c_target"] = "other"
        with patch.dict(self.files, {path: json.dumps(report).encode()}):
            with zipfile.ZipFile(io.BytesIO(self.archive())) as archive:
                with self.assertRaisesRegex(ValueError, "manifest"):
                    ci.check_archive(archive, LOCK, self.reviewed)
        self.files[BASE + "pulse-rust-stream/rust-translation.log"] = b"ERROR translating"
        with zipfile.ZipFile(io.BytesIO(self.archive())) as archive:
            with self.assertRaisesRegex(ValueError, "KaRaMeL"):
                ci.check_archive(archive, LOCK, self.reviewed)

    def test_incomplete_or_changed_archive_fails(self):
        for name in self.files:
            invalid = b"changed" if name.endswith(("-smoke", "SHA256SUMS", ci.STREAM)) else b""
            with self.subTest(name=name), patch.dict(self.files, {name: invalid}):
                with zipfile.ZipFile(io.BytesIO(self.archive())) as archive:
                    with self.assertRaises((ValueError, KeyError)):
                        ci.check_archive(archive, LOCK, self.reviewed)
