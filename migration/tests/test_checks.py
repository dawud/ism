import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_inventory import inventory, without_comments
from check_toolchain import check, read_lock
from check_stream_artifacts import SOURCES, PRODUCTS, digest, validate, check_selection, check_archive
import check_table_artifacts as table_checks
import check_response_artifacts as response_checks
import check_send_artifacts as send_checks
import check_worker_artifacts as worker_checks
import check_runtime_independence as runtime_checks
import check_retired_security as retired_security
import check_ingress_artifacts as ingress_checks
import isolated_candidate


ROOT = Path(__file__).resolve().parents[2]
LOCK = ROOT / "migration/toolchain.lock"


class ToolchainTests(unittest.TestCase):
    def setUp(self):
        self.lock = read_lock(LOCK)
        self.commands = {
            ("/candidate/bin/fstar.exe", "--version"):
                "F* " + self.lock["FSTAR_VERSION"][1:] + "\ncommit=" + self.lock["FSTAR_COMMIT"],
            ("/candidate/bin/krml", "-version"): "KaRaMeL version: " + self.lock["KARAMEL_COMMIT"],
            ("cc", "--version"): "test C compiler",
            ("cc", "-dumpmachine"): "test-target",
        }
        for version in self.lock["Z3_BUNDLED_VERSIONS"].split(","):
            self.commands[(f"/candidate/lib/fstar/z3-{version}/bin/z3", "--version")] = (
                "Z3 version " + version + " - 64 bit")

    def run_check(self):
        with patch("check_toolchain.output", side_effect=lambda *args: self.commands[args]):
            return check(Path("/candidate"), "cc", LOCK)

    def test_correct_bundle_records_separate_generator(self):
        report = self.run_check()
        self.assertEqual(report["selected_solver"], self.lock["Z3_VERSION"])
        self.assertEqual(report["c_target"], "test-target")
        self.assertIn("separate pinned baseline", report["everparse"])

    def test_wrong_compiler_release_fails(self):
        self.commands[("/candidate/bin/fstar.exe", "--version")] = "F* 2026.03.24\ncommit=old"
        with self.assertRaisesRegex(ValueError, "release"):
            self.run_check()

    def test_wrong_compiler_commit_fails(self):
        self.commands[("/candidate/bin/fstar.exe", "--version")] = (
            "F* " + self.lock["FSTAR_VERSION"][1:] + "\ncommit=wrong")
        with self.assertRaisesRegex(ValueError, "commit"):
            self.run_check()

    def test_wrong_karamel_fails(self):
        self.commands[("/candidate/bin/krml", "-version")] = "KaRaMeL version: wrong"
        with self.assertRaisesRegex(ValueError, "KaRaMeL"):
            self.run_check()

    def test_wrong_solver_fails(self):
        self.commands[("/candidate/lib/fstar/z3-4.13.3/bin/z3", "--version")] = "Z3 version 4.8.5"
        with self.assertRaisesRegex(ValueError, "solver"):
            self.run_check()


class InventoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="ism-inventory-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for folder in ("src", "spec", "migration", "docs"):
            (self.root / folder).mkdir()
        (self.root / "src/A.fst").write_text("module A\nopen LowStar.Buffer\nlet x = 0\n")
        (self.root / "src/B.fst").write_text("module B\nopen A\nlet y = A.x\n")
        self.document = self.root / "docs/PULSE_MIGRATION_INVENTORY.md"
        self.rows = ("| `src/A.fst` | verify+extract | buffers | M4 port |\n"
                     "| `src/B.fst` | verify | model | reuse |\n")
        self.document.write_text(self.rows)

    def run_check(self):
        return inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"])["modules"]

    def test_everparse_requires_an_explicit_verification_root(self):
        proof = "src/Header.fst"
        (self.root / proof).write_text("module Header\nlet value = 0\n")
        self.document.write_text(self.rows + f"| `{proof}` | everparse-verify | header | proof |\n")
        with self.assertRaisesRegex(ValueError, "Header.fst: expected uncovered"):
            self.run_check()
        report = inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"], everparse=[proof])
        self.assertEqual(report["modules"][proof]["gate"], "everparse-verify")

    def test_transitive_dependencies_and_callers(self):
        report = self.run_check()
        self.assertEqual(report["src/A.fst"]["local_callers"], ["src/B.fst"])
        self.assertEqual(report["src/B.fst"]["direct_legacy_dependencies"], [])
        self.assertEqual(report["src/B.fst"]["transitive_legacy_dependencies"], ["LowStar.Buffer"])

    def test_worker_model_does_not_import_its_parent(self):
        parent = "src/A.fst"
        worker = "src/B.fst"
        model = "src/A.Model.fst"
        interface = "src/A.Model.fsti"
        (self.root / model).write_text("module A.Model\nlet value = 0\n")
        (self.root / interface).write_text("module A.Model\nval value : int\n")
        self.document.write_text(self.rows +
                                 "| `src/A.Model.fst` | verify | model | reuse |\n"
                                 "| `src/A.Model.fsti` | verify | interface | reuse |\n")
        paths = [parent, worker, model, interface]
        (self.root / worker).write_text("module B\nmodule M = A.Model\nlet y = A.Model.value\n")
        report = inventory(self.root, paths, [parent])["modules"]
        self.assertEqual(report[worker]["local_dependencies"], [model, interface])
        self.assertEqual(report[worker]["transitive_legacy_dependencies"], [])
        self.assertEqual(report[parent]["local_callers"], [])
        (self.root / worker).write_text("module B\nopen A.Model\nlet y = A.x\n")
        report = inventory(self.root, paths, [parent])["modules"]
        self.assertIn(parent, report[worker]["local_dependencies"])
        self.assertEqual(report[worker]["transitive_legacy_dependencies"], ["LowStar.Buffer"])

    def test_undocumented_source_fails(self):
        (self.root / "src/New.fst").write_text("module New\nopen FStar.HyperStack.ST\n")
        with self.assertRaisesRegex(ValueError, "missing=.*src/New.fst"):
            self.run_check()

    def test_stale_entry_fails(self):
        self.document.write_text(self.rows + "| `spec/Gone.fsti` | verify | old | retire |\n")
        with self.assertRaisesRegex(ValueError, "stale=.*spec/Gone.fsti"):
            self.run_check()

    def test_duplicate_fails(self):
        self.document.write_text(self.rows + self.rows)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.run_check()

    def test_extraction_coverage_drift_fails(self):
        with self.assertRaisesRegex(ValueError, "coverage drift"):
            inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst", "src/B.fst"])

    def test_removed_verification_root_fails(self):
        with self.assertRaisesRegex(ValueError, "coverage drift"):
            inventory(self.root, ["src/A.fst"], ["src/A.fst"])

    def test_comments_do_not_create_dependencies(self):
        self.assertNotIn("Steel", without_comments("(* Steel (* nested *) *)\n// Steel\nlet x = 0"))

    def test_candidate_source_must_be_documented(self):
        (self.root / "migration/Pulse.fst").write_text("module Pulse\nopen A\n")
        with self.assertRaisesRegex(ValueError, "missing=.*migration/Pulse.fst"):
            self.run_check()

    def test_candidate_source_must_be_verified(self):
        (self.root / "src/B.fst").write_text("module B\nlet y = 0\n")
        (self.root / "migration/Pulse.fst").write_text("module Pulse\nopen B\n")
        self.document.write_text(self.rows +
            "| `migration/Pulse.fst` | candidate-verify | ownership | M2 port |\n")
        with self.assertRaisesRegex(ValueError, "coverage drift"):
            self.run_check()
        self.document.write_text(self.document.read_text().replace("| verify |", "| verify, candidate-verify |"))
        report = inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"],
                           ["src/B.fst", "migration/Pulse.fst"])["modules"]
        self.assertTrue(report["migration/Pulse.fst"]["candidate_verified"])
        self.assertTrue(report["src/B.fst"]["candidate_verified"])
        self.assertFalse(report["src/A.fst"]["candidate_verified"])
        self.assertIn("migration/Pulse.fst", report["src/B.fst"]["local_callers"])

    def test_candidate_requires_all_local_dependencies(self):
        self.document.write_text(self.rows.replace("| verify |", "| verify, candidate-verify |"))
        with self.assertRaisesRegex(ValueError, "outside verification.*src/A.fst"):
            inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"], ["src/B.fst"])

    def test_candidate_requires_the_implementation_interface(self):
        (self.root / "src/B.fst").write_text("module B\nlet y = 0\n")
        (self.root / "src/B.fsti").write_text("module B\nval y : int\n")
        self.document.write_text(self.rows.replace("| verify |", "| verify, candidate-verify |") +
                                 "| `src/B.fsti` | verify | interface | reuse |\n")
        with self.assertRaisesRegex(ValueError, "outside verification.*src/B.fsti"):
            inventory(self.root, ["src/A.fst", "src/B.fst", "src/B.fsti"], ["src/A.fst"], ["src/B.fst"])

    def test_candidate_rejects_legacy_imports(self):
        self.document.write_text(self.rows.replace("| verify |", "| verify, candidate-verify |"))
        for name in ("LowStar.Buffer", "FStar.HyperStack.ST", "FStar.Monotonic.HyperStack", "Steel.Memory"):
            (self.root / "src/B.fst").write_text(f"module B\nopen {name}\n")
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "legacy APIs.*" + name):
                inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"], ["src/B.fst"])

    def test_nonexistent_candidate_root_fails(self):
        with self.assertRaisesRegex(ValueError, "inconsistent"):
            inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"],
                      ["migration/Missing.fst"])

    def test_candidate_extraction_requires_verification(self):
        with self.assertRaisesRegex(ValueError, "inconsistent"):
            inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"],
                      [], ["src/B.fst"])

    def test_candidate_extraction_coverage_is_recorded(self):
        (self.root / "src/B.fst").write_text("module B\nlet y = 0\n")
        self.document.write_text(self.rows.replace("| verify |", "| verify, candidate-verify+extract |"))
        with self.assertRaisesRegex(ValueError, "coverage drift"):
            self.run_check()
        with self.assertRaisesRegex(ValueError, "coverage drift"):
            inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"], ["src/B.fst"])
        report = inventory(self.root, ["src/A.fst", "src/B.fst"], ["src/A.fst"],
                           ["src/B.fst"], ["src/B.fst"])["modules"]
        self.assertTrue(report["src/B.fst"]["candidate_extracted"])


class IsolatedCandidateTests(unittest.TestCase):
    def test_only_candidate_inputs_enter_the_build(self):
        with tempfile.TemporaryDirectory() as output:
            work = Path(output)
            paths = {"src/security/DNS.Security.Context.fst", "migration/DNS.Migration.PulseSend.fsti",
                     "migration/DNS.Migration.PulseSend.fst"}
            modules = {name: {"candidate_verified": True} for name in paths}
            modules["src/concurrency/DNS.ShellBoundary.fst"] = {"candidate_verified": False}
            candidates, inputs = isolated_candidate.stage(ROOT, work, modules)
            self.assertEqual(candidates, {Path(path) for path in paths})
            self.assertEqual({name.relative_to(work) for name in work.rglob("*.fst*")}, candidates)
            self.assertIn(Path("migration/toolchain.lock"), inputs)
            self.assertFalse(any(work.rglob("*.checked")))
            self.assertFalse(any(work.rglob("*.krml")))
            with self.assertRaisesRegex(ValueError, "empty"):
                isolated_candidate.stage(ROOT, work, {})

    def test_proof_coverage_requires_both_interface_and_implementation(self):
        with tempfile.TemporaryDirectory() as output:
            obj = Path(output)
            candidates = {Path("src/A.fst"), Path("src/A.fsti")}
            (obj / "A.fst.checked").write_bytes(b"impl")
            interface = obj / "A.fsti.checked"
            interface.touch()
            with self.assertRaisesRegex(ValueError, "A.fsti.checked"):
                isolated_candidate.check_coverage(candidates, obj)
            interface.write_bytes(b"interface")
            isolated_candidate.check_coverage(candidates, obj)
            (obj / "B.fst.checked").write_bytes(b"other")
            with self.assertRaisesRegex(ValueError, "B.fst.checked"):
                isolated_candidate.check_coverage(candidates, obj)


def make_environment():
    env = os.environ.copy()
    for key in ("ISM_BACKEND", "BUILD_LANE", "CANDIDATE_LANE", "MAKEFLAGS", "MAKEOVERRIDES",
                "MFLAGS", "GNUMAKEFLAGS"):
        env.pop(key, None)
    return env


class PromotionTests(unittest.TestCase):
    def make(self, *args, success=True):
        result = subprocess.run(["make", "-n", *args], cwd=ROOT, env=make_environment(),
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode == 0, success, result.stdout)
        return result.stdout

    def test_default_verifies_the_entire_pulse_inventory(self):
        commands = self.make("verify")
        declared = commands.split("--candidate ", 1)[1].split(" \\", 1)[0].split()
        actual = [source for line in commands.splitlines() if line.startswith("for f in ")
                  for source in line.split("; do")[0].split()[3:]]
        self.assertCountEqual(actual, declared)
        self.assertEqual(len(set(actual)), 68)
        self.assertIn("migration/DNS.Migration.PulseIngressRust.fst", actual)
        self.assertIn("migration/DNS.Migration.PulseStreamRust.fst", actual)
        self.assertIn("migration/DNS.Migration.PulseShellBoundaryRef32.fst", actual)
        self.assertIn("migration/DNS.Migration.PulseSend.fsti", actual)
        self.assertIn("obj/pulse-v2026.09.13/", commands)
        self.assertIn("check_toolchain.py", commands)
        for option in ("--lax", "--codegen", "--admit_smt_queries"):
            self.assertNotIn(option, commands)

    def test_everparse_checks_the_parser_proofs_with_its_own_compiler(self):
        for backend, output in (("pulse", "generated/pulse-v2026.09.13/everparse"),
                                ("lowstar", "generated/everparse")):
            with self.subTest(backend=backend):
                commands = self.make("everparse-verify", f"ISM_BACKEND={backend}", "EVERPARSE_HOME=/opt/everparse")
                self.assertIn(f"/opt/everparse/bin/fstar.exe --odir {output} --cache_dir {output} ", commands)
                for option in ("--lax", "--admit_smt_queries"):
                    self.assertNotIn(option, commands)

    def test_everparse_propagates_question_proof_failure(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for ext in (".fst", ".fsti", ".c", ".h", "Wrapper.c", "Wrapper.h"):
                (root / ("DNSProtocol" + ext)).write_text("fixture")
            compiler = root / "bin/fstar.exe"
            compiler.parent.mkdir()
            compiler.write_text('#!/bin/sh\nfor src do :; done\necho "$src"\n'
                                'test "$src" != src/protocol/DNS.Protocol.Parser.EverParseQuestion.fst\n')
            compiler.chmod(0o755)
            result = subprocess.run(["make", "-o", "everparse-generate", "everparse-verify",
                                     f"EVERPARSE_HOME={root}", f"EVERPARSE_OUT_DIR={root}"],
                                    cwd=ROOT, env=make_environment(), text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            sources = [line for line in result.stdout.splitlines() if line.startswith("src/")]
            expected = [
                "src/protocol/DNS.Protocol.ParserModel.fst",
                "src/transport/DNS.QUIC.StreamModel.fst",
                "src/concurrency/DNS.Worker.MinimalModel.fst",
                "src/concurrency/DNS.Worker.QuestionModel.fst",
                "src/protocol/DNS.Protocol.Parser.EverParseAdapter.fst",
                "src/protocol/DNS.Protocol.Parser.EverParseHeader.fsti",
                "src/protocol/DNS.Protocol.Parser.EverParseHeader.fst",
                "src/protocol/DNS.Protocol.Parser.EverParseName.fst",
                "src/protocol/DNS.Protocol.Parser.EverParseLabels.fsti",
                "src/protocol/DNS.Protocol.Parser.EverParseLabels.fst",
                "src/protocol/DNS.Protocol.Parser.EverParseQuestion.fsti",
                "src/protocol/DNS.Protocol.Parser.EverParseQuestion.fst",
            ]
            self.assertEqual(sources[-len(expected):], expected)

    def test_default_build_requires_guarded_ingress_and_all_smokes(self):
        commands = self.make("check", "PULSE_GUARDED_INGRESS_ENABLED=0", "PULSE_INGRESS_ENABLED=0")
        for forbidden in ("DNS_ShellBoundary.c", "legacy_shell_oracle.c", "link_krml_compat_stubs.c",
                          "/opt/karamel/", "rustc", "parser_support.c"):
            self.assertNotIn(forbidden, commands)
        for required in ("--warn_error +250", "/bin/krml", "generated/pulse-v2026.09.13/everparse/",
                         "ism_pulse_worker_everparse.c", "-DISM_USE_PULSE_GUARDED_INGRESS=1",
                         "-DISM_USE_PULSE_WORKER=1", "-fsyntax-only shell/msquic_runtime.c"):
            self.assertIn(required, commands)
        for name in ("stream", "table", "response", "send", "worker", "ingress"):
            recorded = commands.index(f"check_{name}_artifacts.py record")
            checked = commands.index(f"check_{name}_artifacts.py check")
            self.assertLess(recorded, checked)
            self.assertLess(checked, commands.index("check_worker_artifacts.py bridge"))
        inspected = commands.index("check_runtime_independence.py --ingress")
        for test in ("link", "send-runtime", "worker-runtime", "ingress-runtime",
                     "guarded-ingress-runtime", "connection", "stream"):
            self.assertGreater(commands.index(f"\ndist/pulse-v2026.09.13/runtime/{test}-smoke"), inspected)
        for test in ("link", "lifecycle", "listener"):
            self.assertIn(f"\ndist/pulse-v2026.09.13/msquic-runtime-{test}-smoke", commands)

    def test_direct_manifest_checks_do_not_rebuild_products(self):
        commands = self.make("pulse-worker-artifacts-check")
        self.assertIn("check_worker_artifacts.py check", commands)
        self.assertNotIn(" record ", commands)
        self.assertNotIn("fstar.exe", commands)

    def test_fallback_is_explicit_and_separate(self):
        baseline = self.make("check", "ISM_BACKEND=lowstar")
        self.assertIn("dist/DNS_Protocol.c", baseline)
        self.assertIn("check_retired_security.py --binary", baseline)
        self.assertNotIn("obj/pulse-", baseline)
        self.assertNotIn("ISM_USE_PULSE", baseline)
        self.assertIn("ISM_BACKEND", self.make("verify", "ISM_BACKEND=unknown", success=False))
        self.assertIn("Low* baseline", self.make("verify", "BUILD_LANE=stable", success=False))
        self.assertIn("ISM_BACKEND=pulse", self.make("verify", "ISM_BACKEND=lowstar",
                                                   "BUILD_LANE=pulse-v2026.09.13", success=False))
        for target in ("pulse-integration-check", "pulse-guarded-ingress-integration-check",
                       "pulse-parser-everparse-check", "pulse-worker-everparse-check"):
            self.assertIn("ISM_BACKEND=lowstar", self.make(target, success=False))

    def test_build_context_and_image_selection(self):
        self.assertEqual((ROOT / ".containerignore").read_text(), (ROOT / ".dockerignore").read_text())
        for suffix, backend in (("", "pulse"), (".candidate", "pulse"), (".lowstar", "lowstar")):
            recipe = (ROOT / ("Containerfile" + suffix)).read_text()
            self.assertIn("ENV ISM_BACKEND=" + backend, recipe)
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        self.assertIn(":lowstar make check", workflow)
        self.assertIn(":latest make -j2 check", workflow)


class MakeTests(unittest.TestCase):
    def dry_run(self, target, *args):
        return subprocess.check_output(["make", "-n", target, "ISM_BACKEND=lowstar", *args],
                                       cwd=ROOT, env=make_environment(), text=True)

    def test_rust_pilot_uses_checked_dependencies_and_local_outputs(self):
        commands = self.dry_run("pulse-rust-smoke", "BUILD_LANE=exploration-test")
        output = "dist/exploration-test/pulse-rust"
        self.assertIn("obj/exploration-test/pulse-pilot", commands)
        self.assertIn("--cache_checked_modules", commands)
        self.assertIn("DNS.Migration.PulseShellBoundaryRef32.fst", commands)
        self.assertIn("Pulse.Lib.Pervasives", commands)
        self.assertIn("-warn-error @1@2@4@5@15", commands)
        self.assertIn(f"--test {output}/pulse_value_ffi.rs", commands)
        self.assertIn(f"--crate-type staticlib {output}/pulse_value_ffi.rs", commands)
        for option in ("--no_cmi", "--lax", "--admit_smt_queries", "dist/pulse-rust/"):
            self.assertNotIn(option, commands)
        wrapper = (ROOT / "migration/rust/pulse_value_ffi.rs").read_text()
        self.assertNotIn("#[path", wrapper)
        self.assertIn("#[forbid(unsafe_code)]", wrapper)

    def test_rust_stream_uses_checked_stream_sources_without_changing_c_extraction(self):
        commands = self.dry_run("pulse-rust-stream-smoke", "BUILD_LANE=exploration-test")
        output = "dist/exploration-test/pulse-rust-stream"
        sources = ("src/transport/DNS.QUIC.StreamModel.fst", "migration/DNS.Migration.PulseStream.fst",
                   "migration/DNS.Migration.PulseStreamRust.fst", "migration/DNS.Migration.PulseIngress.fst",
                   "migration/DNS.Migration.PulseIngressRust.fst")
        self.assertIn("for f in " + " ".join(sources), commands)
        self.assertIn("--cache_dir obj/exploration-test/pulse-rust-stream", commands)
        self.assertIn("--cache_checked_modules", commands)
        self.assertIn("--warn_error +250", commands)
        self.assertIn("-warn-error @1@2@4@5@15", commands)
        self.assertIn("-backend rust", commands)
        self.assertIn("DNS.Migration.PulseStreamRust+DNS.Migration.PulseIngressRust=", commands)
        self.assertIn("DNS.Migration.PulseStreamRust DNS.Migration.PulseIngressRust Pulse.Lib.Pervasives", commands)
        self.assertNotIn("DNS.Migration.PulseIngress DNS.Migration.PulseIngressRust", commands)
        self.assertIn(f"test -s {output}/dns/migration_pulsestreamrust_dns_migration_pulseingressrust.rs", commands)
        self.assertIn(f"--crate-type rlib -F unsafe-code {output}/pulse_stream.rs", commands)
        self.assertIn("--test -F unsafe-code migration/rust/pulse_stream_smoke.rs", commands)
        self.assertIn(f"rustdoc --edition=2021 --test {output}/pulse_stream.rs", commands)
        self.assertEqual(commands.count(f"--extern pulse_stream={output}/libpulse_stream.rlib"), 2)
        for option in ("--no_cmi", "--lax", "--admit_smt_queries", "-drop ", "-library ",
                       "check_toolchain.py", "pulse-rust/", "dist/candidate-"):
            self.assertNotIn(option, commands)
        c_build = self.dry_run("candidate-stream-extract")
        self.assertIn(sources[2], c_build)
        ingress = self.dry_run("candidate-ingress-extract")
        self.assertIn(sources[-1], ingress)
        self.assertNotIn("PulseIngressRust", ingress.split("--codegen krml", 1)[1])
        self.assertNotIn("PulseStreamRust", c_build.split("--codegen krml", 1)[1])
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        required, optional = workflow.split("  latest-fstar-migration:", 1)
        self.assertIn("make pulse-rust-stream-smoke", optional)
        self.assertNotIn("pulse-rust-stream-smoke", required)

    def test_rust_stream_comparison_rebuilds_the_pinned_c_module_separately(self):
        commands = self.dry_run("pulse-rust-stream-compare", "BUILD_LANE=exploration-test")
        archive = "dist/exploration-test/rust-stream-oracle/pulse-stream/libism_pulse_stream.a"
        self.assertIn("check_toolchain.py", commands)
        self.assertIn("check_stream_artifacts.py record", commands)
        self.assertIn("migration/rust/pulse_stream_oracle.c", commands)
        self.assertIn("migration/rust/pulse_stream_compare.rs", commands)
        library = "dist/exploration-test/pulse-rust-stream/libpulse_stream.rlib"
        self.assertEqual(commands.count(f"--extern pulse_stream={library}"), 3)
        self.assertIn(archive, commands)
        self.assertNotIn("dist/candidate-", commands)
        self.assertNotIn("dist/pulse-v", commands)
        self.assertNotIn("pulse_stream_oracle", self.dry_run("candidate-check"))

    def test_rust_stream_shell_uses_the_reviewed_module_and_separate_abi(self):
        target = "pulse-rust-stream-shell-smoke"
        commands = self.dry_run(target, "BUILD_LANE=exploration-test")
        output = "dist/exploration-test/pulse-rust-stream"
        self.assertIn("sha256sum --check -", commands)
        self.assertIn("--crate-type staticlib -D warnings -C panic=abort", commands)
        self.assertIn("migration/rust/pulse_stream_ffi.rs", commands)
        self.assertIn(f"{output}/compare {output}/oracle {output}/ffi-oracle", commands)
        self.assertIn(f"check_stream_artifacts.py selection --object {output}/ism_shell.o", commands)
        link = commands.split("migration/rust/pulse_stream_shell_smoke.c", 1)[1]
        for entry in ("ism_shell.o", "shell/pulse_stream_adapter.c", "shell/pulse_table_adapter.c",
                      "shell/pulse_send_adapter.c", "libism_pulse_send.a", "libism_pulse_table.a",
                      "libpulse_stream_ffi.a", f"{output}/shell-smoke"):
            self.assertIn(entry, link)
        for entry in ("libism_pulse_stream.a", "libism_pulse_ingress.a", "ism_pulse_stream.c"):
            self.assertNotIn(entry, link)
        self.assertNotIn("-DISM_USE_PULSE_INGRESS", commands)
        self.assertNotIn("pulse_stream_ffi.rs", self.dry_run("pulse-rust-stream-smoke"))

    def test_rust_combined_shell_checks_both_implementations_during_a_send(self):
        target = "pulse-rust-ingress-shell-smoke"
        commands = self.dry_run(target, "BUILD_LANE=exploration-test")
        for item in ("-DISM_INGRESS_DIRECT_TEST", "-DISM_SEND_INGRESS_DIRECT_TEST",
                     "-DISM_USE_PULSE_INGRESS=1", "-DISM_USE_PULSE_GUARDED_INGRESS=1",
                     "-DDNS_Migration_PulseSend_ingress_while_pending=ism_rust_ingress_while_pending",
                     "migration/rust/pulse_pending_adapter.c", "ingress-compare", "pending-compare",
                     "pulse-rust-stream/guarded-c", "pulse-rust-stream/guarded-rust"):
            self.assertIn(item, commands)
        before, rust = commands.split("-DISM_TEST_RUST_INGRESS", 1)
        self.assertIn("libism_pulse_ingress.a", before)
        self.assertIn("libism_pulse_send.a", before)
        for item in ("pulse_ingress_shell_smoke.c", "rust-send.o", "pending-adapter.o",
                     "DNS_Migration_PulseSend.o", "libpulse_stream_ffi.a"):
            self.assertIn(item, rust)
        for item in ("libism_pulse_ingress.a", "libism_pulse_send.a", "libism_pulse_stream.a"):
            self.assertNotIn(item, rust)
        for gate in ("check", "candidate-check", "pulse-rust-stream-shell-smoke"):
            self.assertNotIn("ism_rust_ingress_while_pending", self.dry_run(gate))

    def test_rust_runtime_uses_guarded_callbacks_in_a_separate_directory(self):
        target = "pulse-rust-runtime-check"
        commands = self.dry_run(target, "BUILD_LANE=stable", "PULSE_GUARDED_INGRESS_ENABLED=0")
        root = "dist/exploration-v2026.09.13"
        for item in (f"{root}/pulse-rust/pulse-value-ffi-smoke", f"{root}/pulse-rust-stream/guarded-rust",
                     "candidate-response-c-smoke", "candidate-worker-c-smoke", "check_toolchain.py",
                     "DNS.Protocol.Parser.EverParseAdapter.fst", "-DISM_TEST_RUST_INGRESS=1",
                     "-DISM_USE_PULSE_GUARDED_INGRESS=1", "-DISM_ENABLE_MSQUIC=1", "--rust-ingress",
                     f"{root}/rust-runtime/rustc.txt", f"{root}/rust-runtime/SHA256SUMS"):
            self.assertIn(item, commands)
        for name in ("stream", "ingress", "table", "send", "response", "worker"):
            self.assertIn(f"check_{name}_artifacts.py check --directory {root}/rust-stream-oracle/", commands)
        link = next(line for line in commands.splitlines() if line.startswith("cc ") and "msquic_stream_smoke.o" in line)
        for item in ("msquic_runtime.o", "ism_event_queue.o", "ism_pulse_worker_everparse.o",
                     "libism_pulse_table.a", "libism_pulse_response.a", "libism_pulse_worker.a",
                     "rust-send.o", "pending-adapter.o", "send-functions.o", "libpulse_stream_ffi.a"):
            self.assertIn(item, link)
        for item in ("libism_pulse_send.a", "libism_pulse_ingress.a", "libism_pulse_stream.a", "DNS_Migration_PulseSend.o"):
            self.assertNotIn(item, link)
        self.assertIn("--wrap=ism_pulse_ingress_fragment -L /opt/msquic/lib", commands)
        for name in ("ingress-runtime", "guarded-ingress-runtime", "worker-runtime", "send-runtime",
                     "link", "connection", "stream"):
            self.assertLess(commands.index("--rust-ingress"), commands.index(f"\n{root}/rust-runtime/{name}-smoke"))
        self.assertIn("stream-smoke shell/msquic_loopback_cert.pem shell/msquic_loopback_key.pem", commands)
        for item in ("/opt/karamel/", "dist/pulse-v", "dist/candidate-", "dist/pulse-guarded-ingress-runtime-"):
            self.assertNotIn(item, commands)
        for gate in ("check", "pulse-guarded-ingress-runtime-check", "pulse-rust-ingress-shell-smoke"):
            self.assertNotIn("--rust-ingress", self.dry_run(gate))

    def test_rust_runtime_job_retains_evidence_and_reports_failures(self):
        other, job = (ROOT / ".github/workflows/verify.yml").read_text().split("  pinned-rust-stream:", 1)
        self.assertNotIn("pulse-rust-runtime-check", other)
        for item in ("github.event_name == 'schedule'", "github.event_name == 'workflow_dispatch'",
                     "continue-on-error: true", "Containerfile.migration", "Containerfile.lowstar",
                     "--build-arg PULSE_IMAGE=localhost/verified-dns-server:rust-stream",
                     "set -o pipefail", "make -j2 pulse-rust-runtime-check 2>&1 | tee rust-runtime.log",
                     "if: always()", "actions/upload-artifact@", "rust-runtime-${{ github.sha }}",
                     "rust-translation.log", "toolchain.json", "*-manifest.json", "dist/exploration-*/rust-runtime/"):
            self.assertIn(item, job)
        self.assertIn("COPY migration/toolchain.lock /opt/ism/toolchain.lock",
                      (ROOT / "Containerfile.migration").read_text())

    def test_rust_stream_shell_rejects_a_change_to_the_reviewed_module(self):
        with tempfile.TemporaryDirectory() as work:
            source = Path(work) / "migration_pulsestreamrust_dns_migration_pulseingressrust.rs"
            source.write_text("fn changed() {}")
            result = subprocess.run(
                ["make", "-o", "pulse-rust-stream-compare", "pulse-rust-stream-shell-smoke",
                 f"PULSE_RUST_STREAM_FILE={source}", f"DIST_DIR={work}", "RUSTC=false"],
                cwd=ROOT, env=dict(make_environment(), LC_ALL="C"),
                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(f"{source}: FAILED", result.stdout)
            self.assertNotIn("--crate-type staticlib", result.stdout)

    def test_rust_assessment_rejects_stale_modules_and_translation_errors(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            output = root / "dist/pulse-rust"
            (output / "dns").mkdir(parents=True)
            compiler = root / "bin/fstar.exe"
            compiler.parent.mkdir()
            compiler.write_text('#!/bin/sh\necho test > "$OUTPUT/out.krml"\n')
            compiler.chmod(0o755)
            translator = root / "bin/krml"
            modules = [output / f"dns/migration_pulseshellboundary{suffix}.rs"
                       for suffix in ("value", "ref32")]
            for generated, error in ((1, ""), (2, "ERROR translating"), (2, "")):
                with self.subTest(generated=generated, error=error):
                    for path in modules:
                        path.write_text("stale")
                    translator.write_text("#!/bin/sh\n" + "".join(
                        f'echo fresh > "{path}"\n' for path in modules[:generated]
                    ) + f'echo "{error}"\n')
                    translator.chmod(0o755)
                    result = subprocess.run(
                        ["make", "assess-pulse-pilot-rust", f"FSTAR_HOME={root}",
                         f"DIST_DIR={root}/dist", f"OBJ_DIR={root}/obj"],
                        cwd=ROOT, env=dict(make_environment(), OUTPUT=str(output)),
                        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                    self.assertEqual(result.returncode == 0, generated == 2 and not error, result.stdout)

    def test_candidate_artifacts_are_isolated_and_no_rust(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        self.assertIn("obj/candidate-v2026.09.13/pulse-pilot", commands)
        self.assertIn("dist/candidate-v2026.09.13/pulse-c", commands)
        self.assertNotIn("rustc", commands)
        self.assertNotIn("--odir obj/pulse-pilot", commands)
        self.assertIn("-fstar /candidate/bin/fstar.exe", commands)
        self.assertIn("--smt /candidate/lib/fstar/z3-4.13.3/bin/z3", commands)
        self.assertIn("-fsopt --cache_dir -fsopt dist/candidate-v2026.09.13/pulse-c/checked", commands)

    def test_isolated_build_and_selected_runtime(self):
        commands = self.dry_run("candidate-isolated-check")
        self.assertLess(commands.index("check_inventory.py"), commands.index("isolated_candidate.py"))
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        self.assertIn("make candidate-isolated-check", workflow)
        self.assertIn("FSTAR_HOME=/missing KRML_HOME=/missing pulse-guarded-ingress-runtime-check", workflow)
        runtime = self.dry_run("pulse-guarded-ingress-runtime-check", "FSTAR_HOME=/missing", "KRML_HOME=/missing")
        for forbidden in ("/missing/", "fstar.exe", "legacy_shell_oracle.c", "DNS_ShellBoundary.c"):
            self.assertNotIn(forbidden, runtime)
        callbacks = [line for line in runtime.splitlines() if "_smoke.o " in line and "cc " in line
                     and ("msquic_connection_smoke.o" in line or "msquic_stream_smoke.o" in line)]
        self.assertEqual(len(callbacks), 2)
        for link in callbacks:
            self.assertNotIn("/link_", link)

    def test_arithmetic_helpers_are_specific_to_the_parser(self):
        for target in ("c-link-smoke", "msquic-runtime-connection-smoke", "msquic-runtime-stream-smoke",
                       "pulse-ingress-differential-check", "pulse-worker-everparse-check",
                       "pulse-guarded-ingress-integration-check"):
            with self.subTest(target=target):
                self.assertNotIn("link_krml_compat_stubs.c", self.dry_run(target))
        self.assertIn("link_krml_compat_stubs.c", self.dry_run("pulse-parser-everparse-check"))

    def test_exploration_artifacts_are_isolated(self):
        commands = self.dry_run("verify", "BUILD_LANE=exploration-test", "FSTAR_HOME=/other")
        self.assertIn("--cache_dir obj/exploration-test", commands)
        self.assertIn("for f in", commands)
        self.assertIn("$f || exit $?", commands)

    def test_real_stream_proofs_and_checked_extraction_are_required(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in src/transport/DNS.QUIC.StreamModel.fst"))
        for name in ("src/transport/DNS.QUIC.StreamModel.Tests.fst",
                     "migration/DNS.Migration.PulseStream.fst",
                     "migration/DNS.Migration.PulseStream.Tests.fst"):
            self.assertIn(name, loop)
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/stream", commands)
        extraction = self.dry_run("candidate-stream-extract", "FSTAR_HOME=/candidate")
        self.assertIn("--codegen krml --extract 'DNS.QUIC.StreamModel DNS.Migration.PulseStream Pulse.Lib.Pervasives'", extraction)
        self.assertNotIn("--no_cmi", extraction)
        self.assertNotIn("--lax", extraction)
        self.assertIn("-warn-error @2@4@15", extraction)
        self.assertIn("pulse-stream/out.krml", extraction)
        self.assertIn("pulse-stream/libism_pulse_stream.a", commands)
        self.assertIn("check_stream_artifacts.py record", commands)

    def test_combined_ingress_proofs_are_required_and_clients_not_extracted(self):
        implementation = "migration/DNS.Migration.PulseIngress.fst"
        clients = "migration/DNS.Migration.PulseIngress.Tests.fst"
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in " + implementation))
        self.assertIn(clients, loop)
        focused = self.dry_run("candidate-ingress-verify", "FSTAR_HOME=/candidate")
        self.assertIn("$f || exit $?", focused)
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/ingress", focused)
        self.assertIn("--include obj/candidate-v2026.09.13/stream", focused)
        self.assertIn("migration/DNS.Migration.PulseStream.Tests.fst", focused)
        for forbidden in ("--codegen", "--extract", "--lax", "--no_cmi", "rustc"):
            self.assertNotIn(forbidden, focused)
        inventory_commands = self.dry_run("migration-inventory-check")
        candidate, extracted = inventory_commands.split("--candidate ", 1)[1].split("--candidate-extracted", 1)
        for source in (implementation, clients):
            self.assertIn(source, candidate)
        self.assertIn(implementation, extracted)
        self.assertNotIn(clients, extracted)
        for line in commands.splitlines():
            if "--extract '" in line or "-bundle '" in line:
                self.assertNotIn("DNS.Migration.PulseIngress.Tests", line)

    def test_combined_ingress_extraction_is_strict_and_standalone(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        for required in ("pulse-ingress/out.krml", "-warn-error @2@4@15", "--warn_error +250",
                         "-DISM_INGRESS_DIRECT_TEST", "pulse-ingress-abi-smoke",
                         "check_ingress_artifacts.py record"):
            self.assertIn(required, commands)
        focused = self.dry_run("candidate-ingress-c-smoke", "FSTAR_HOME=/candidate")
        for forbidden in ("--lax", "--no_cmi", "rustc", "spec/Steel", "shell/ism_shell.c",
                          "pulse-stream/libism_pulse_stream.a"):
            self.assertNotIn(forbidden, focused)
        stable = self.dry_run("pulse-ingress-differential-check")
        self.assertIn("check_ingress_artifacts.py check", stable)
        self.assertIn("-DISM_INGRESS_LEGACY_TEST", stable)
        self.assertIn("libism_pulse_ingress.a", stable)
        self.assertNotIn("DNS_Migration_PulseIngress.c", stable)
        self.assertNotIn("ISM_USE_PULSE", stable)
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        self.assertIn("make pulse-ingress-differential-check", workflow)

    def test_combined_ingress_keeps_baseline_and_runtime_selection(self):
        commands = self.dry_run("verify")
        self.assertIn("src/transport/DNS.QUIC.MsQuicIngress.fst", commands)
        self.assertNotIn("migration/DNS.Migration.PulseIngress", commands)
        extraction = self.dry_run("extract")
        self.assertIn("src/transport/DNS.QUIC.MsQuicIngress.fst", extraction)
        for target in ("pulse-integration-check", "pulse-table-integration-check",
                       "pulse-response-integration-check", "pulse-send-integration-check",
                       "pulse-worker-integration-check", "pulse-worker-runtime-check"):
            commands = self.dry_run(target)
            self.assertNotIn("DNS.Migration.PulseIngress", commands)
            self.assertNotIn("libism_pulse_ingress.a", commands)

    def test_combined_ingress_lane_requires_runtime_gates(self):
        commands = self.dry_run("pulse-ingress-integration-check")
        for expected in ("-DISM_USE_PULSE_INGRESS=1", "check_ingress_artifacts.py check",
                         "check_ingress_artifacts.py selection", "--ingress",
                         "dist/pulse-ingress-integration-v2026.09.13",
                         "dist/pulse-ingress-runtime-v2026.09.13",
                         "pulse_ingress_runtime_smoke.c", "--wrap=ism_pulse_ingress_fragment",
                         "worker-differential", "stream-differential", "stream-smoke",
                         "msquic-runtime-stream-smoke"):
            self.assertIn(expected, commands)
        for line in commands.splitlines():
            if " -o " in line:
                self.assertNotIn("libism_pulse_stream.a", line)
        runtime = self.dry_run("pulse-ingress-runtime-check")
        for forbidden in ("DNS_ShellBoundary.c", "link_krml_compat_stubs.c",
                          "DNS_Migration_PulseIngress.c", "candidate-ingress-extract"):
            self.assertNotIn(forbidden, runtime)
        self.assertIn("#undef ISM_USE_PULSE_INGRESS", (ROOT / "migration/c/legacy_shell_oracle.c").read_text())

    def test_guarded_ingress_lane_requires_runtime_and_selection_checks(self):
        commands = self.dry_run("pulse-guarded-ingress-integration-check")
        for expected in ("-DISM_USE_PULSE_GUARDED_INGRESS=1", "-DISM_USE_PULSE_INGRESS=1",
                         "--guarded-ingress", "pulse_guarded_ingress_runtime_smoke.c",
                         "--wrap=ism_pulse_send_ingress", "--wrap=ism_pulse_send_check_input",
                         "pulse-guarded-ingress-integration-v2026.09.13",
                         "pulse-guarded-ingress-runtime-v2026.09.13", "worker-differential",
                         "stream-differential", "msquic-runtime-stream-smoke"):
            self.assertIn(expected, commands)
        runtime = self.dry_run("pulse-guarded-ingress-runtime-check")
        self.assertNotIn("DNS_ShellBoundary.c", runtime)
        self.assertNotIn("link_krml_compat_stubs.c", runtime)
        self.assertIn("pulse-guarded-ingress-integration-check", (ROOT / ".github/workflows/verify.yml").read_text())

    def test_guarded_ingress_keeps_earlier_lanes_separate(self):
        for target in ("c-link-smoke", "pulse-integration-check", "pulse-table-integration-check",
                       "pulse-response-integration-check", "pulse-send-integration-check",
                       "pulse-worker-integration-check", "pulse-ingress-integration-check"):
            commands = self.dry_run(target)
            self.assertNotIn("-DISM_USE_PULSE_GUARDED_INGRESS=1", commands)
            self.assertNotIn("pulse_guarded_ingress_runtime_smoke.c", commands)

    def test_mixed_gate_selects_pulse_without_mixing_extraction_inputs(self):
        commands = self.dry_run("pulse-integration-check")
        self.assertIn("check_stream_artifacts.py check", commands)
        self.assertIn("check_stream_artifacts.py selection", commands)
        self.assertIn("-DISM_USE_PULSE_STREAM=1", commands)
        self.assertIn("SMOKE_DIR=dist/pulse-integration-v2026.09.13", commands)
        self.assertIn("SHELL_IMPL_SOURCE=obj/pulse-integration-v2026.09.13/ism_shell.o", commands)
        self.assertIn("msquic-runtime-stream-smoke", commands)
        self.assertIn("pulse_stream_differential.c", commands)
        self.assertNotIn("DNS_Migration_PulseStream.c", commands)
        self.assertNotIn("candidate-stream-extract", commands)

    def test_table_proofs_and_standalone_c_are_required(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in src/transport/DNS.QUIC.TableModel.fst"))
        for name in ("src/transport/DNS.QUIC.TableModel.Tests.fst",
                     "migration/DNS.Migration.PulseMultiplexer.fst",
                     "migration/DNS.Migration.PulseMultiplexer.Tests.fst"):
            self.assertIn(name, loop)
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/multiplexer", commands)
        extraction = self.dry_run("candidate-multiplexer-extract", "FSTAR_HOME=/candidate")
        self.assertNotIn("--no_cmi", extraction)
        self.assertNotIn("--lax", extraction)
        self.assertIn("--warn_error +250", extraction)
        self.assertIn("-warn-error @2@4@15", extraction)
        self.assertIn("pulse-multiplexer/out.krml", extraction)
        self.assertIn("migration/c/pulse_multiplexer_smoke.c", commands)
        self.assertNotIn("DNS_Migration_PulseMultiplexer", self.dry_run("pulse-integration-check"))

    def test_table_model_regressions_stay_verification_only(self):
        commands = self.dry_run("migration-inventory-check")
        verified = commands.split("--verified ", 1)[1].split("--extracted", 1)[0]
        extracted = commands.split("--extracted ", 1)[1].split("--candidate", 1)[0]
        self.assertIn("src/transport/DNS.QUIC.TableModel.Tests.fst", verified)
        self.assertNotIn("src/transport/DNS.QUIC.TableModel.Tests.fst", extracted)
        self.assertIn("src/transport/DNS.QUIC.TableModel.fst", extracted)

    def test_table_abi_and_integrated_selection_are_required(self):
        candidate = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        self.assertIn("pulse_table_abi_smoke.c", candidate)
        self.assertIn("check_table_artifacts.py record", candidate)
        commands = self.dry_run("pulse-table-integration-check")
        for expected in ("check_table_artifacts.py check", "check_table_artifacts.py selection",
                         "-DISM_USE_PULSE_TABLE=1", "shell/pulse_table_adapter.c",
                         "pulse_table_differential.c", "legacy_shell_oracle.c",
                         "libism_pulse_table.a", "msquic-runtime-stream-smoke",
                         "SMOKE_DIR=dist/pulse-table-integration-v2026.09.13"):
            self.assertIn(expected, commands)
        self.assertNotIn("DNS_Migration_PulseMultiplexer.c", commands)
        self.assertNotIn("candidate-multiplexer-extract", commands)
        self.assertNotIn("-DISM_USE_PULSE_TABLE=1", self.dry_run("pulse-integration-check"))

    def test_candidate_runs_shared_audit_and_binary_zone_cases(self):
        proof = self.dry_run("candidate-audit-verify", "FSTAR_HOME=/candidate")
        aggregate = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        stable, candidate = self.dry_run("migration-inventory-check").split("--candidate ", 1)
        verified, extracted = stable.split("--extracted ", 1)
        pulse, generated = candidate.split("--candidate-extracted ", 1)
        for path in ("src/logic/DNS.Zone.Parser.fst", "src/protocol/DNS.ProofAudit.Model.Tests.fst",
                     "src/transport/DNS.QUIC.StreamModel.Tests.fst"):
            for commands in (proof, aggregate, verified, pulse):
                self.assertIn(path, commands)
            for commands in (extracted, generated):
                self.assertNotIn(path, commands)
        self.assertIn("src/protocol/DNS.ProofAudit.Tests.fst", verified)
        self.assertNotIn("src/protocol/DNS.ProofAudit.Tests.fst", proof)
        self.assertNotIn("--lax", proof)
        self.assertNotIn("--codegen", proof)

    def test_stable_import_retirement(self):
        import json

        with tempfile.TemporaryDirectory() as output:
            subprocess.check_output(
                ["make", "migration-inventory-check", f"CANDIDATE_DIST_DIR={output}"], cwd=ROOT)
            modules = json.loads((Path(output) / "inventory.json").read_text())["modules"]

        names = {entry["module"] for entry in modules.values()}
        for name in ("Steel.ST.Util", "EverCrypt.Helpers", "Spec.Agile.Cipher",
                     "DNS.Security.Gateway", "DNS.Security.Handshake", "EverCrypt.AEAD", "EverCrypt.Cipher"):
            self.assertNotIn(name, names)

        context = modules["src/security/DNS.Security.Context.fst"]
        self.assertEqual(context["gate"], "verify+extract, candidate-verify")
        self.assertIn("src/security/DNS.Security.Context.fst", self.dry_run("candidate-audit-verify"))
        self.assertFalse(context["candidate_extracted"])
        self.assertEqual(context["local_dependencies"], [])
        self.assertEqual(context["transitive_legacy_dependencies"], [])
        memory = modules["spec/Steel.Memory.fsti"]
        self.assertEqual(memory["gate"], "verify+extract")
        self.assertEqual(memory["local_callers"], ["src/concurrency/DNS.Cache.Sharded.fst"])

    def test_retired_security_checks_run_before_smoke_binaries(self):
        extraction = self.dry_run("extract")
        self.assertIn("-bundle DNS.ShellBoundary=DNS.Security.Context,", extraction)
        self.assertIn("check_retired_security.py --generated dist", extraction)
        for target in ("c-link-smoke", "msquic-runtime-connection-smoke", "msquic-runtime-stream-smoke"):
            commands = self.dry_run(target, "SMOKE_DIR=custom")
            check = f"check_retired_security.py --binary custom/{target}"
            self.assertLess(commands.index(f"-o custom/{target}"), commands.index(check))
            self.assertLess(commands.index(check), commands.rindex(f"\ncustom/{target}"))

    def test_sequential_cache_proofs_and_inventory(self):
        proof = self.dry_run("candidate-cache-verify", "FSTAR_HOME=/candidate")
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/cache", proof)
        self.assertIn("--include obj/candidate-v2026.09.13/parser", proof)
        self.assertIn("src/protocol/DNS.Protocol.Serializer.fst", proof)
        self.assertNotIn("--lax", proof)
        self.assertNotIn("--codegen", proof)
        aggregate = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        stable, candidate = self.dry_run("migration-inventory-check").split("--candidate ", 1)
        verified, extracted = stable.split("--extracted ", 1)
        pulse, generated = candidate.split("--candidate-extracted ", 1)
        shared = ("src/logic/DNS.Recursive.Security.fst", "src/logic/DNS.Recursive.CacheModel.fst",
                  "src/logic/DNS.Recursive.CacheModel.Tests.fst")
        lowstar = ("src/logic/DNS.Recursive.Cache.fst", "src/concurrency/DNS.Cache.Sharded.fst",
                   "src/concurrency/DNS.Cache.Sharded.Tests.fst")
        for path in lowstar:
            self.assertNotIn(path, proof)
        for path in (*shared, *lowstar):
            self.assertIn(path, verified)
            self.assertNotIn(path, extracted)
        for path in (*shared, "migration/DNS.Migration.PulseCache.fst",
                     "migration/DNS.Migration.PulseCache.Tests.fst"):
            self.assertIn(path, proof)
            self.assertIn(path, aggregate)
            self.assertIn(path, pulse)
            self.assertNotIn(path, generated)

    def test_full_worker_proofs_include_the_parser_zone_and_buffers(self):
        proof = self.dry_run("candidate-full-worker-verify", "FSTAR_HOME=/candidate")
        for root in ("DNS.Protocol.Serializer", "DNS.Migration.PulseParser",
                     "DNS.Migration.PulseWorkerReady", "DNS.Migration.PulseResponse",
                     "DNS.Zone.RadixTree", "DNS.Worker.FullModel", "DNS.Worker.FullModel.Tests",
                     "DNS.Migration.PulseWorker", "DNS.Migration.PulseWorker.Tests"):
            self.assertIn(f"/{root}.fst", proof)
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/full-worker", proof)
        self.assertNotIn("--lax", proof)
        self.assertNotIn("--codegen", proof)
        self.assertNotIn("src/concurrency/DNS.Worker.fst", proof)
        self.assertIn("migration/DNS.Migration.PulseWorker.Tests.fst",
                      self.dry_run("candidate-check", "FSTAR_HOME=/candidate"))

    def test_full_worker_stays_out_of_both_extraction_sets(self):
        inventory = self.dry_run("migration-inventory-check")
        stable, candidate = inventory.split("--candidate ", 1)
        verified, extracted = stable.split("--extracted ", 1)
        pulse, generated = candidate.split("--candidate-extracted ", 1)
        shared = ("src/logic/DNS.Zone.RadixTree.fst", "src/concurrency/DNS.Worker.FullModel.fst",
                  "src/concurrency/DNS.Worker.FullModel.Tests.fst")
        for path in (*shared, "src/concurrency/DNS.Worker.fst", "src/concurrency/DNS.Worker.Tests.fst"):
            self.assertIn(path, verified)
            self.assertNotIn(path, extracted)
        for path in (*shared, "migration/DNS.Migration.PulseWorker.fst",
                     "migration/DNS.Migration.PulseWorker.Tests.fst"):
            self.assertIn(path, pulse)
            self.assertNotIn(path, generated)

    def test_scheduler_proofs_and_inventory(self):
        root = "migration/DNS.Migration.PulseShellScheduler"
        proof = self.dry_run("candidate-verify", "FSTAR_HOME=/candidate")
        self.assertIn(f"for f in {root}.fst {root}.Tests.fst", proof)
        obj = "obj/candidate-v2026.09.13"
        self.assertIn(f"--cache_dir {obj}/scheduler", proof)
        for directory in ("worker", "send", "response", "ingress", "multiplexer", "stream"):
            self.assertIn(f"--include {obj}/{directory}", proof)
        self.assertNotIn("--lax", proof)
        inventory = self.dry_run("migration-inventory-check")
        stable, candidate = inventory.split("--candidate ", 1)
        verified, extracted = candidate.split("--candidate-extracted ", 1)
        self.assertNotIn(root, stable)
        self.assertIn(f"{root}.fst", verified)
        self.assertIn(f"{root}.Tests.fst", verified)
        self.assertIn(f"{root}.fst", extracted)
        self.assertNotIn(f"{root}.Tests.fst", extracted)

    def test_scheduler_extraction_and_standalone_c(self):
        extraction = self.dry_run("candidate-scheduler-extract", "FSTAR_HOME=/candidate")
        for expected in ("--warn_error +250", "-warn-error @1@2@4@5@15",
                         "--codegen krml", "pulse-scheduler/out.krml"):
            self.assertIn(expected, extraction)
        modules = extraction.split("--extract '", 1)[1].split("'", 1)[0].split()
        self.assertIn("DNS.Migration.PulseShellScheduler", modules)
        self.assertFalse(any(".Tests" in module for module in modules))
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        self.assertIn("migration/c/pulse_scheduler_smoke.c", commands)
        self.assertIn("dist/candidate-v2026.09.13/pulse-scheduler/pulse-scheduler-smoke",
                      commands.splitlines())
        self.assertNotIn("pulse-scheduler", self.dry_run("pulse-worker-runtime-check"))

    def test_worker_proofs_and_extraction_are_required_without_runtime_selection(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in src/concurrency/DNS.Worker.MinimalModel.fst"))
        roots = ("src/concurrency/DNS.Worker.MinimalModel.fst",
                 "src/concurrency/DNS.Worker.MinimalModel.Tests.fst",
                 "src/concurrency/DNS.Worker.QuestionModel.fst",
                 "src/concurrency/DNS.Worker.QuestionModel.Tests.fst",
                 "migration/DNS.Migration.PulseWorkerMinimal.fst",
                 "migration/DNS.Migration.PulseWorkerMinimal.Tests.fst",
                 "migration/DNS.Migration.PulseWorkerQuestion.fst",
                 "migration/DNS.Migration.PulseWorkerQuestion.Tests.fst",
                 "migration/DNS.Migration.PulseWorkerReady.fst")
        for name in roots:
            self.assertIn(name, loop)
        proof = self.dry_run("candidate-worker-verify", "FSTAR_HOME=/candidate")
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/worker", proof)
        self.assertIn("--include src/concurrency", proof)
        self.assertIn("--include src/transport", proof)
        self.assertIn("--include obj/candidate-v2026.09.13/stream", proof)
        self.assertIn("migration/DNS.Migration.PulseStream.fst", proof)
        self.assertNotIn("--codegen", proof)
        self.assertNotIn("--lax", proof)
        self.assertNotIn("rustc", proof)
        inventory = self.dry_run("migration-inventory-check")
        stable_extracted = inventory.split("--extracted ", 1)[1].split("--candidate ", 1)[0]
        candidate_extracted = inventory.split("--candidate-extracted ", 1)[1]
        for name in roots:
            self.assertNotIn(name, stable_extracted)
            if name.endswith(".Tests.fst"):
                self.assertNotIn(name, candidate_extracted)
            else:
                self.assertIn(name, candidate_extracted)
        for name in roots[:4]:
            self.assertIn(name, self.dry_run("verify"))
        ready = ("src/concurrency/DNS.Worker.ReadyModel.fst",
                 "src/concurrency/DNS.Worker.ReadyModel.Tests.fst",
                 "migration/DNS.Migration.PulseWorkerReady.Tests.fst")
        for name in ready:
            self.assertIn(name, loop)
            self.assertIn(name, worker_checks.SOURCES)
            self.assertNotIn(name, candidate_extracted)
        self.assertIn("--include obj/candidate-v2026.09.13/multiplexer", proof)
        self.assertIn("migration/DNS.Migration.PulseMultiplexer.Tests.fst", proof)
        for name in (*ready[:2], "src/concurrency/DNS.ShellScheduler.Tests.fst"):
            self.assertIn(name, self.dry_run("verify"))
            self.assertNotIn(name, stable_extracted)
        self.assertIn("-fsopt --include -fsopt src/concurrency", self.dry_run("extract"))
        for target in ("pulse-integration-check", "pulse-table-integration-check",
                       "pulse-response-integration-check", "pulse-send-integration-check"):
            self.assertNotIn("PulseWorkerMinimal", self.dry_run(target))
            self.assertNotIn("PulseWorkerQuestion", self.dry_run(target))

    def test_worker_c_gate_is_strict_and_separate_from_everparse(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        for expected in ("pulse-worker-direct-smoke", "pulse-worker-abi-smoke",
                         "ism_pulse_worker.c", "DNS_Migration_PulseWorkerMinimal.c",
                         "DNS_Migration_PulseWorkerReady.c", "DNS_Migration_PulseWorkerReady.o",
                         "DNS_Migration_PulseWorkerMinimal.o", "check_worker_artifacts.py record"):
            self.assertIn(expected, commands)
        extraction = self.dry_run("candidate-worker-extract", "FSTAR_HOME=/candidate")
        for expected in ("--warn_error +250", "-warn-error @2@4@15", "-fparentheses",
                         "--codegen krml", "pulse-worker/out.krml"):
            self.assertIn(expected, extraction)
        for forbidden in ("--lax", "--no_cmi", "rustc", "ism_pulse_worker_everparse.c",
                          "-Wno-parentheses", "DNSProtocolWrapper.c"):
            self.assertNotIn(forbidden, extraction)
        self.assertNotIn("ism_pulse_worker_everparse.c", commands)

    def test_worker_bridge_uses_stable_generation_and_neutral_archive_only(self):
        commands = self.dry_run("pulse-worker-everparse-check")
        for expected in ("everparse.sh", "DNSProtocolWrapper.c", "ism_pulse_worker_everparse.c",
                         "check_worker_artifacts.py check", "check_worker_artifacts.py bridge",
                         "pulse_worker_everparse_smoke.c", "libism_pulse_worker.a"):
            self.assertIn(expected, commands)
        for forbidden in ("DNS_Migration_PulseWorkerQuestion.c", "candidate-worker-extract",
                          "-DISM_USE_PULSE_WORKER", "pulse_worker_smoke.c"):
            self.assertNotIn(forbidden, commands)

    def test_header_builders_have_public_extraction_and_versioned_abi(self):
        extraction = self.dry_run("candidate-worker-extract", "FSTAR_HOME=/candidate")
        self.assertIn("-bundle 'DNS.Migration.PulseWorkerMinimal=DNS.Worker.MinimalModel,DNS.Migration.PulseWorkerMinimal,Pulse.Lib.Pervasives'", extraction)
        header = (ROOT / "migration/c/ism_pulse_worker.h").read_text()
        self.assertIn("#define ISM_PULSE_WORKER_ABI_VERSION 3U", header)
        commands = self.dry_run("pulse-worker-integration-check")
        for symbol in ("ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror"):
            self.assertIn(symbol, header)
            self.assertNotIn("--wrap=" + symbol, commands)
        self.assertIn("--wrap=ism_pulse_worker_dispatch", commands)
        self.assertIn("--wrap=ism_pulse_worker_validate_question", commands)

    def test_worker_runtime_lane_is_cumulative_and_uses_neutral_abi(self):
        commands = self.dry_run("pulse-worker-integration-check")
        for feature in ("STREAM", "TABLE", "RESPONSE", "SEND", "WORKER"):
            self.assertIn("-DISM_USE_PULSE_" + feature + "=1", commands)
        for expected in ("check_worker_artifacts.py check", "check_worker_artifacts.py selection",
                         "shell/pulse_worker_adapter.c", "ism_pulse_worker_everparse.c",
                         "libism_pulse_worker.a", "pulse_worker_differential.c",
                         "legacy_shell_oracle.c", "pulse_worker_runtime_smoke.c",
                         "--wrap=ism_pulse_worker_dispatch", "--wrap=ism_pulse_worker_abi_version",
                         "pulse_response_adapter.o --worker", "--wrap=ism_pulse_response_prepare",
                         "--wrap=ism_pulse_response_abi_version",
                         "SMOKE_DIR=dist/pulse-worker-integration-v2026.09.13",
                         "msquic-runtime-stream-smoke", "msquic-runtime-lifecycle-smoke",
                         "msquic-runtime-listener-smoke", "msquic-runtime-connection-smoke"):
            self.assertIn(expected, commands)
        for forbidden in ("DNS_Migration_PulseWorkerQuestion.c", "candidate-worker-extract",
                          "DNS_Migration_PulseWorkerMinimal.c", "pulse_worker_smoke.c", "--include migration"):
            self.assertNotIn(forbidden, commands)
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        self.assertIn("pulse-send-integration-check pulse-worker-integration-check", workflow)
        self.assertIn("dist/pulse-worker-integration-*/", workflow)
        self.assertIn("obj/pulse-worker-integration-*/", workflow)

    def test_worker_runtime_has_no_legacy_build_inputs(self):
        commands = self.dry_run("pulse-worker-runtime-check")
        for required in ("check_runtime_independence.py", "-MMD", "--dependencies", "--binary",
                         "pulse_runtime_link_smoke.c", "pulse_send_runtime_smoke.c",
                         "pulse_worker_runtime_smoke.c", "msquic_connection_smoke.c", "msquic_stream_smoke.c",
                         "ism_pulse_worker_everparse.c", "DNSProtocolWrapper.c", "everparse.sh"):
            self.assertIn(required, commands)
        for forbidden in ("DNS_ShellBoundary.c", "DNS_ShellResponseBoundary.c", "DNS_Protocol.c",
                          "link_krml_compat_stubs.c", "legacy_shell_oracle.c", "-I dist ",
                          "-I dist/internal", "--codegen", "--extract"):
            self.assertNotIn(forbidden, commands)
        self.assertIn("make pulse-worker-runtime-check", self.dry_run("pulse-worker-integration-check"))

    def test_worker_selection_does_not_change_earlier_lanes(self):
        for target in ("c-link-smoke", "pulse-integration-check", "pulse-table-integration-check",
                       "pulse-response-integration-check", "pulse-send-integration-check"):
            commands = self.dry_run(target)
            for forbidden in ("-DISM_USE_PULSE_WORKER=1", "shell/pulse_worker_adapter.c",
                              "libism_pulse_worker.a", "pulse_response_adapter.o --worker",
                              "--wrap=ism_pulse_response_prepare"):
                self.assertNotIn(forbidden, commands)

    def test_response_proofs_are_required_and_focused_gate_remains_proof_only(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in src/transport/DNS.QUIC.ResponseModel.fst"))
        for name in ("src/transport/DNS.QUIC.ResponseModel.Tests.fst",
                     "migration/DNS.Migration.PulseResponse.fst",
                     "migration/DNS.Migration.PulseResponse.Tests.fst"):
            self.assertIn(name, loop)
        proofs = self.dry_run("candidate-response-verify", "FSTAR_HOME=/candidate")
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/response", proofs)
        self.assertIn("--include obj/candidate-v2026.09.13/stream", proofs)
        self.assertNotIn("--codegen", proofs)
        self.assertNotIn("--lax", proofs)
        self.assertNotIn("rustc", proofs)

    def test_send_interface_is_backed_by_checked_implementation_before_clients(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        loop = next(line for line in commands.splitlines()
                    if line.startswith("for f in migration/DNS.Migration.PulseSend.fsti"))
        self.assertIn("PulseSend.fsti migration/DNS.Migration.PulseSend.fst "
                      "migration/DNS.Migration.PulseSend.Tests.fst "
                      "migration/DNS.Migration.PulseSend.Reservation.Tests.fst "
                      "migration/DNS.Migration.PulseSend.Identity.Tests.fst "
                      "migration/DNS.Migration.PulseSend.Ingress.Tests.fst "
                      "migration/DNS.Migration.PulseSend.Close.Tests.fst", loop)
        proofs = self.dry_run("candidate-send-verify", "FSTAR_HOME=/candidate")
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/send", proofs)
        for dependency in ("multiplexer", "response", "stream", "ingress"):
            self.assertIn(f"--include obj/candidate-v2026.09.13/{dependency}", proofs)
        self.assertNotIn("--codegen", proofs)
        self.assertNotIn("--lax", proofs)
        self.assertNotIn("rustc", proofs)

    def test_send_extraction_excludes_clients_and_stable_roots(self):
        commands = self.dry_run("migration-inventory-check")
        candidate = commands.split("--candidate ", 1)[1].split("--candidate-extracted", 1)[0]
        stable = commands.split("--candidate ", 1)[0]
        extracted = commands.split("--candidate-extracted", 1)[1]
        for suffix in ("fsti", "fst", "Tests.fst", "Reservation.Tests.fst", "Identity.Tests.fst", "Ingress.Tests.fst"):
            name = f"migration/DNS.Migration.PulseSend.{suffix}"
            self.assertIn(name, candidate)
            self.assertNotIn(name, stable)
            if suffix in ("fsti", "fst"):
                self.assertIn(name, extracted)
            else:
                self.assertNotIn(name, extracted)

    def test_send_c_gate_is_strict_and_required(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        for name in ("pulse_send_smoke.c", "pulse_send_abi_smoke.c", "ism_pulse_send.c",
                     "pulse-send-ingress-direct-smoke", "pulse-send-ingress-abi-smoke",
                     "pulse-send-allocation-smoke", "check_send_artifacts.py record"):
            self.assertIn(name, commands)
        extraction = self.dry_run("candidate-send-extract", "FSTAR_HOME=/candidate")
        self.assertIn("--warn_error +250", extraction)
        self.assertIn("-warn-error @2@4@15", extraction)
        self.assertIn("FStar.Pervasives.Native", extraction)
        self.assertIn("Pulse.Lib.Box", extraction)
        self.assertIn("--cache_dir obj/candidate-v2026.09.13/send", extraction)
        self.assertNotIn("--lax", extraction)
        self.assertNotIn("rustc", extraction)
        self.assertIn("-Wl,--wrap=malloc,--wrap=calloc,--wrap=free", commands)

    def test_guarded_ingress_extraction_excludes_proof_helpers_and_clients(self):
        for suffix in ("fst", "fsti"):
            source = (ROOT / f"migration/DNS.Migration.PulseSend.{suffix}").read_text()
            self.assertNotRegex(source, r"noextract\s+fn ingress_while_pending")
        commands = self.dry_run("candidate-send-extract", "FSTAR_HOME=/candidate")
        extraction = next(line for line in commands.splitlines() if "--codegen krml --extract" in line)
        self.assertIn("DNS.Migration.PulseIngress", extraction)
        self.assertNotIn("DNS.Migration.PulseSend.Ingress.Tests", extraction)
        self.assertNotIn("DNS.Migration.PulseSend.Close.Tests", extraction)
        source = (ROOT / "migration/DNS.Migration.PulseSend.fsti").read_text()
        for helper in ("ingress_target", "guarded_ingress_result"):
            self.assertRegex(source, r"noextract\s+let " + helper)

    def test_send_archive_is_not_selected_in_existing_runtime_lanes(self):
        for target in ("c-link-smoke", "pulse-integration-check", "pulse-table-integration-check",
                       "pulse-response-integration-check"):
            commands = self.dry_run(target)
            self.assertNotIn("libism_pulse_send.a", commands)
            self.assertNotIn("ism_pulse_send.c", commands)
            self.assertNotIn("-DISM_USE_PULSE_SEND=1", commands)

    def test_send_mixed_gate_selects_all_four_archives_and_runtime_checks(self):
        commands = self.dry_run("pulse-send-integration-check")
        for expected in ("-DISM_USE_PULSE_STREAM=1", "-DISM_USE_PULSE_TABLE=1",
                         "-DISM_USE_PULSE_RESPONSE=1", "-DISM_USE_PULSE_SEND=1",
                         "check_send_artifacts.py check", "check_send_artifacts.py selection",
                         "shell/pulse_send_adapter.c", "pulse_send_runtime_smoke.c",
                         "--transport obj/pulse-send-integration-v2026.09.13/msquic_adapter.o",
                         "--runtime obj/pulse-send-integration-v2026.09.13/msquic_runtime.o",
                         "--queue obj/pulse-send-integration-v2026.09.13/ism_event_queue.o",
                         "SMOKE_DIR=dist/pulse-send-integration-v2026.09.13",
                         "-Wl,--wrap=malloc,--wrap=calloc,--wrap=free",
                         "c-compile-smoke", "c-link-smoke", "msquic-runtime-compile-smoke",
                         "msquic-runtime-link-smoke", "msquic-runtime-connection-smoke",
                         "msquic-runtime-lifecycle-smoke", "msquic-runtime-listener-smoke",
                         "msquic-runtime-stream-smoke"):
            self.assertIn(expected, commands)
        for name in ("stream", "table", "response", "send"):
            self.assertIn(f"libism_pulse_{name}.a", commands)
        self.assertNotIn("DNS_Migration_PulseSend.c", commands)
        self.assertNotIn("candidate-send-extract", commands)
        self.assertNotIn("rustc", commands)
        workflow = (ROOT / ".github/workflows/verify.yml").read_text()
        self.assertIn("make pulse-integration-check pulse-table-integration-check pulse-response-integration-check pulse-send-integration-check", workflow)
        self.assertIn("dist/pulse-send-integration-*/", workflow)
        self.assertIn("dist/candidate-*/pulse-send/", workflow)

    def test_response_inventory_distinguishes_stable_and_candidate_extraction(self):
        commands = self.dry_run("migration-inventory-check")
        verified = commands.split("--verified ", 1)[1].split("--extracted", 1)[0]
        extracted = commands.split("--extracted ", 1)[1].split("--candidate", 1)[0]
        candidate = commands.split("--candidate ", 1)[1].split("--candidate-extracted", 1)[0]
        candidate_extracted = commands.split("--candidate-extracted ", 1)[1]
        self.assertIn("src/transport/DNS.QUIC.ResponseModel.Tests.fst", verified)
        self.assertNotIn("src/transport/DNS.QUIC.ResponseModel.Tests.fst", extracted)
        self.assertIn("src/transport/DNS.QUIC.ResponseModel.fst", extracted)
        for name in ("src/transport/DNS.QUIC.ResponseModel.fst",
                     "src/transport/DNS.QUIC.ResponseModel.Tests.fst",
                     "migration/DNS.Migration.PulseResponse.fst",
                     "migration/DNS.Migration.PulseResponse.Tests.fst"):
            self.assertIn(name, candidate)
            if name.endswith(".Tests.fst"):
                self.assertNotIn(name, candidate_extracted)
            else:
                self.assertIn(name, candidate_extracted)

    def test_response_checked_extraction_and_abi_smoke_are_required(self):
        commands = self.dry_run("candidate-check", "FSTAR_HOME=/candidate")
        for expected in ("pulse_response_smoke.c", "check_response_artifacts.py record",
                         "pulse-response/libism_pulse_response.a"):
            self.assertIn(expected, commands)
        extraction = self.dry_run("candidate-response-extract", "FSTAR_HOME=/candidate")
        for expected in ("--warn_error +250", "-warn-error @2@4@15", "--codegen krml",
                         "pulse-response/out.krml"):
            self.assertIn(expected, extraction)
        self.assertNotIn("--lax", extraction)
        self.assertNotIn("--no_cmi", extraction)

    def test_response_mixed_gate_preserves_separate_older_lanes(self):
        commands = self.dry_run("pulse-response-integration-check")
        for expected in ("-DISM_USE_PULSE_STREAM=1", "-DISM_USE_PULSE_TABLE=1",
                         "-DISM_USE_PULSE_RESPONSE=1", "shell/pulse_response_adapter.c",
                         "check_response_artifacts.py check", "check_response_artifacts.py selection",
                         "pulse_response_differential.c", "legacy_shell_oracle.c",
                         "pulse_response_handoff_smoke.c", "response-handoff-smoke",
                         "libism_pulse_response.a", "msquic-runtime-stream-smoke",
                         "SHELL_IMPL_SOURCE=obj/pulse-response-integration-v2026.09.13/ism_shell.o"):
            self.assertIn(expected, commands)
        self.assertNotIn("DNS_Migration_PulseResponse.c", commands)
        self.assertNotIn("candidate-response-extract", commands)
        for target in ("pulse-integration-check", "pulse-table-integration-check"):
            self.assertNotIn("-DISM_USE_PULSE_RESPONSE=1", self.dry_run(target))

    def test_stream_regressions_remain_in_stable_verify_not_extraction(self):
        commands = self.dry_run("migration-inventory-check")
        verified = commands.split("--verified ", 1)[1].split("--extracted", 1)[0]
        extracted = commands.split("--extracted ", 1)[1].split("--candidate", 1)[0]
        self.assertIn("src/transport/DNS.QUIC.StreamModel.Tests.fst", verified)
        self.assertNotIn("src/transport/DNS.QUIC.StreamModel.Tests.fst", extracted)
        self.assertIn("src/transport/DNS.QUIC.StreamModel.fst", extracted)

    def test_verify_uses_single_roots_and_stops_at_first_failure(self):
        with tempfile.TemporaryDirectory(prefix="ism-verify-driver-test-") as directory:
            root = Path(directory)
            (root / "bin").mkdir()
            compiler = root / "bin/fstar.exe"
            compiler.write_text('#!/bin/sh\n[ "$#" -eq 1 ] || exit 99\n'
                                'printf "%s\\n" "$1" >> "$ISM_TEST_CALLS"\n'
                                '[ "$1" != fail.fst ] || exit 19\n')
            compiler.chmod(0o755)
            calls = root / "calls"
            result = subprocess.run(
                ["make", "verify", "ISM_BACKEND=lowstar", f"FSTAR_HOME={root}", f"OBJ_DIR={root}/obj",
                 "FSTAR_OPTS=", "ALL_FST_FILES=ok.fst fail.fst never.fst"],
                cwd=ROOT, env=dict(make_environment(), ISM_TEST_CALLS=str(calls)),
                text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(calls.read_text().splitlines(), ["ok.fst", "fail.fst"])


class RetiredSecurityTests(unittest.TestCase):
    def test_generated_files_reject_retired_names_and_declarations(self):
        with tempfile.TemporaryDirectory() as output:
            root = Path(output)
            (root / "internal").mkdir()
            header = root / "internal/DNS_ShellBoundary.h"
            header.write_text("typedef int DNS_Security_Context_supported_alg;\n")
            (root / "DNS_Protocol.c").write_text("int dns(void) { return 0; }\n")
            manifest = root / "Makefile.include"
            entries = "ALL_C_FILES=DNS_Protocol.c\nALL_H_FILES=internal/DNS_ShellBoundary.h"
            manifest.write_text(entries + "\n")
            retired_security.check_generated(root)
            for name in ("EverCrypt_AEAD.h", "EverCrypt_Cipher.h"):
                manifest.write_text(entries + f" {name}\n")
                with self.assertRaisesRegex(ValueError, name):
                    retired_security.check_generated(root)
            manifest.write_text(entries + "\n")
            header.write_text("extern int EverCrypt_Cipher_validate_client_hello(void);\n")
            with self.assertRaisesRegex(ValueError, "retired security symbol"):
                retired_security.check_generated(root)
            manifest.write_text("ALL_C_FILES=DNS_Protocol.c\n")
            with self.assertRaisesRegex(ValueError, "ALL_H_FILES"):
                retired_security.check_generated(root)

    def test_linked_symbols_reject_imports_and_definitions(self):
        with patch("check_retired_security.subprocess.check_output") as nm:
            nm.return_value = ""
            with self.assertRaisesRegex(ValueError, "main"):
                retired_security.check_binary("smoke")
            clean = "0001 T main\n0002 T DNS_ShellBoundary_dispatch\n"
            nm.return_value = clean
            retired_security.check_binary("smoke")
            for symbol in ("U EverCrypt_AEAD_decrypt_authenticated", "U EverCrypt_Cipher_validate_client_hello",
                           "0003 t DNS_Security_Gateway_decrypt", "0004 T DNS_Security_Handshake_process_crypto_frame"):
                nm.return_value = clean + symbol + "\n"
                with self.subTest(symbol=symbol), self.assertRaisesRegex(ValueError, "retired security symbol"):
                    retired_security.check_binary("smoke")


class HandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-pulse-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
                           sources={name: digest(self.root / name) for name in SOURCES},
                           products={name: digest(self.output / name) for name in PRODUCTS})
        self.manifest = self.output / "stream-manifest.json"
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_stream_artifacts.check_archive"):
            return validate(self.root, self.output, target)

    def test_matching_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_source_fails(self):
        for name in (SOURCES[0], "shell/pulse_stream_adapter.h"):
            with self.subTest(name=name):
                path = self.root / name
                before = path.read_text()
                path.write_text("changed")
                with self.assertRaisesRegex(ValueError, "Stale or changed"):
                    self.run_check()
                path.write_text(before)

    def test_changed_archive_fails(self):
        (self.output / "libism_pulse_stream.a").write_text("stale archive")
        with self.assertRaisesRegex(ValueError, "Stale or changed"):
            self.run_check()

    def test_wrong_target_fails(self):
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")

    def test_wrong_abi_fails(self):
        import json
        self.report["abi"] = 2
        self.manifest.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(ValueError, "ABI version"):
            self.run_check()

    def test_wrong_lock_fails(self):
        import json
        self.report["lock"]["FSTAR_COMMIT"] = "wrong"
        self.manifest.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(ValueError, "lock mismatch"):
            self.run_check()

    def test_missing_manifest_entry_fails(self):
        import json
        del self.report["products"][PRODUCTS[0]]
        self.manifest.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.run_check()

    def test_missing_pulse_fin_or_legacy_ingress_fails(self):
        with self.assertRaisesRegex(ValueError, "selecting Pulse"):
            check_selection({"ism_pulse_ingress_data"})
        with self.assertRaisesRegex(ValueError, "selecting Pulse"):
            check_selection({"ism_pulse_ingress_data", "ism_pulse_ingress_fin",
                             "DNS_ShellBoundary_dispatch_authenticated_stream_data_via_scheduler"})

    def test_all_pulse_entry_points_pass(self):
        check_selection({"ism_pulse_ingress_data", "ism_pulse_ingress_fin", "memset"})

    def test_stream_archive_requires_dispatch_wrappers(self):
        members = "DNS_Migration_PulseStream.o\nism_pulse_stream.o\n"
        wrappers = {"DNS_Migration_PulseStream_dispatch_authenticated_stream_data",
                    "DNS_Migration_PulseStream_dispatch_authenticated_stream_fin"}
        with patch("check_stream_artifacts.subprocess.check_output", return_value=members):
            for missing in wrappers:
                with patch("check_stream_artifacts.undefined_symbols", return_value=wrappers - {missing}):
                    with self.assertRaisesRegex(ValueError, "shell wrappers"):
                        check_archive(self.output)
            with patch("check_stream_artifacts.undefined_symbols", return_value=wrappers):
                check_archive(self.output)

    def test_unexpected_archive_member_fails(self):
        with patch("check_stream_artifacts.subprocess.check_output", return_value="mock_runtime.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                check_archive(self.output)

    def test_missing_runtime_implementation_fails(self):
        members = "DNS_Migration_PulseStream.o\nism_pulse_stream.o\n"
        with patch("check_stream_artifacts.subprocess.check_output", return_value=members), \
                patch("check_stream_artifacts.undefined_symbols", return_value={"Pulse_Lib_Reference_op_Bang"}):
            with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                check_archive(self.output)


class TableHandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-table-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in table_checks.SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in table_checks.PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
            sources={name: digest(self.root / name) for name in table_checks.SOURCES},
            products={name: digest(self.output / name) for name in table_checks.PRODUCTS})
        self.manifest = self.output / table_checks.MANIFEST
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_table_artifacts.check_archive"):
            return validate(self.root, self.output, target, **table_checks.options())

    def test_matching_table_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_table_abi_source_or_archive_fails(self):
        for path in (self.root / "migration/c/ism_pulse_table.h",
                     self.root / "shell/pulse_stream_adapter.h",
                     self.output / "libism_pulse_table.a"):
            with self.subTest(path=path):
                before = path.read_text()
                path.write_text("changed")
                with self.assertRaisesRegex(ValueError, "Stale or changed"):
                    self.run_check()
                path.write_text(before)

    def test_wrong_table_target_or_missing_product_fails(self):
        import json
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")
        del self.report["products"][table_checks.PRODUCTS[0]]
        self.manifest.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.run_check()

    def test_table_selection_rejects_missing_pulse_or_legacy_cleanup(self):
        shell = {"ism_pulse_table_find", "ism_pulse_table_open", "ism_pulse_table_close"}
        adapter = {"ism_pulse_table_apply", "ism_pulse_table_abi_version"}
        table_checks.check_selection(shell, adapter)
        for name in shell:
            with self.assertRaisesRegex(ValueError, "selecting Pulse"):
                table_checks.check_selection(shell - {name}, adapter)
        for name in ("DNS_ShellBoundary_dispatch_stream_reset_via_scheduler",
                     "DNS_ShellBoundary_dispatch_response_send_finished_via_scheduler",
                     "DNS_ShellResponseBoundary_complete_response_send_for_stream",
                     "DNS_QUIC_Multiplexer_close_stream"):
            with self.assertRaisesRegex(ValueError, "selecting Pulse"):
                table_checks.check_selection(shell | {name}, adapter)
        with self.assertRaisesRegex(ValueError, "candidate ABI"):
            table_checks.check_selection(shell, set())

    def test_table_archive_rejects_extra_members_and_runtime_shims(self):
        with patch("check_table_artifacts.subprocess.check_output", return_value="mock_runtime.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                table_checks.check_archive(self.output)
        members = "DNS_Migration_PulseMultiplexer.o\nism_pulse_table.o\n"
        with patch("check_table_artifacts.subprocess.check_output", return_value=members), \
             patch("check_stream_artifacts.undefined_symbols", return_value={"Pulse_Lib_Reference_op_Bang"}):
            with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                table_checks.check_archive(self.output)
        with patch("check_table_artifacts.subprocess.check_output", return_value=members), \
             patch("check_stream_artifacts.undefined_symbols",
                   return_value={"DNS_Migration_PulseMultiplexer_close_stream"}):
            with self.assertRaisesRegex(ValueError, "close dispatcher"):
                table_checks.check_archive(self.output)


class ResponseHandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-response-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in response_checks.SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in response_checks.PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
            sources={name: digest(self.root / name) for name in response_checks.SOURCES},
            products={name: digest(self.output / name) for name in response_checks.PRODUCTS})
        self.manifest = self.output / response_checks.MANIFEST
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_response_artifacts.check_archive"):
            return validate(self.root, self.output, target, **response_checks.options())

    def test_matching_response_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_response_sources_or_archive_fail(self):
        for path in (self.root / "migration/c/ism_pulse_response.h",
                     self.root / "migration/c/pulse_response_ranges.h",
                     self.root / "migration/DNS.Migration.PulseResponse.fst",
                     self.output / "libism_pulse_response.a"):
            with self.subTest(path=path):
                before = path.read_text()
                path.write_text("changed")
                with self.assertRaisesRegex(ValueError, "Stale or changed"):
                    self.run_check()
                path.write_text(before)

    def test_wrong_target_abi_lock_or_missing_product_fails(self):
        import copy
        import json
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")
        for change, message in (("abi", "ABI version"), ("lock", "lock mismatch"),
                                ("products", "Incomplete")):
            report = copy.deepcopy(self.report)
            if change == "abi":
                report["abi"] = 2
            elif change == "lock":
                report["lock"]["FSTAR_COMMIT"] = "wrong"
            else:
                del report["products"][response_checks.PRODUCTS[0]]
            self.manifest.write_text(json.dumps(report))
            with self.assertRaisesRegex(ValueError, message):
                self.run_check()

    def test_selection_requires_pulse_and_preserved_descriptor_handoff(self):
        shell = {"ism_pulse_prepare_doq_response"}
        adapter = {"ism_pulse_response_frame", "ism_pulse_response_abi_version",
                   "DNS_ShellResponseBoundary_prepare_response_send_for_stream"}
        response_checks.check_selection(shell, adapter)
        with self.assertRaisesRegex(ValueError, "selecting Pulse"):
            response_checks.check_selection(set(), adapter)
        for name in adapter:
            with self.assertRaisesRegex(ValueError, "candidate ABI"):
                response_checks.check_selection(shell, adapter - {name})
        for name in ("DNS_ShellResponseBoundary_prepare_doq_response_send_for_stream",
                     "DNS_ShellResponseBoundary_copy_response_bytes_with_prefix"):
            with self.assertRaisesRegex(ValueError, "selecting Pulse"):
                response_checks.check_selection(shell | {name}, adapter)
            with self.assertRaisesRegex(ValueError, "candidate ABI"):
                response_checks.check_selection(shell, adapter | {name})

    def test_archive_rejects_extra_members_and_runtime_shims(self):
        with patch("check_response_artifacts.subprocess.check_output", return_value="mock_runtime.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                response_checks.check_archive(self.output)
        members = "DNS_Migration_PulseResponse.o\nism_pulse_response.o\n"
        with patch("check_response_artifacts.subprocess.check_output", return_value=members), \
             patch("check_stream_artifacts.undefined_symbols", return_value={"Pulse_Lib_Array_op_Array_Access"}):
            with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                response_checks.check_archive(self.output)

    def test_descriptor_exports_are_required(self):
        members = "DNS_Migration_PulseResponse.o\nism_pulse_response.o\n"
        for missing in (None, "ism_pulse_response_prepare", "DNS_Migration_PulseResponse_prepare_descriptor"):
            exports = "\n".join("0000 T " + name for name in response_checks.EXPORTS - {missing})
            with patch("check_response_artifacts.subprocess.check_output", side_effect=[members, exports]), \
                    patch("check_stream_artifacts.undefined_symbols", return_value=set()):
                if missing is None:
                    response_checks.check_archive(self.output)
                else:
                    with self.assertRaisesRegex(ValueError, "exports"):
                        response_checks.check_archive(self.output)

    def test_worker_requires_descriptor_and_rejects_legacy_helpers(self):
        shell = {"ism_pulse_prepare_doq_response", "ism_pulse_prepare_response"}
        adapter = {"ism_pulse_response_frame", "ism_pulse_response_abi_version", "ism_pulse_response_prepare"}
        response_checks.check_selection(shell, adapter, worker=True)
        for index, symbols in enumerate((shell, adapter)):
            for symbol in symbols:
                wrong = [set(shell), set(adapter)]
                wrong[index].remove(symbol)
                with self.assertRaises(ValueError):
                    response_checks.check_selection(*wrong, worker=True)
            for legacy in ("DNS_ShellBoundary_shell_phase_code",
                           "DNS_ShellResponseBoundary_prepare_response_send_for_stream"):
                wrong = [set(shell), set(adapter)]
                wrong[index].add(legacy)
                with self.assertRaisesRegex(ValueError, "legacy shell helper"):
                    response_checks.check_selection(*wrong, worker=True)

    def test_descriptor_selection_is_worker_only(self):
        header = (ROOT / "migration/c/ism_pulse_response.h").read_text()
        self.assertIn("ISM_PULSE_RESPONSE_ABI_VERSION 2U", header)
        for missing in ("DNS_Migration_PulseResponse_prepare_descriptor", "ism_pulse_response_prepare"):
            self.assertIn(missing, response_checks.EXPORTS)


class SendHandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-send-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in send_checks.SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in send_checks.PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
            sources={name: digest(self.root / name) for name in send_checks.SOURCES},
            products={name: digest(self.output / name) for name in send_checks.PRODUCTS})
        self.manifest = self.output / send_checks.MANIFEST
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_send_artifacts.check_archive"):
            return validate(self.root, self.output, target, **send_checks.options())

    def test_matching_send_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_contract_adapter_or_archive_fails(self):
        for path in (self.root / "migration/DNS.Migration.PulseSend.fsti",
                     self.root / "migration/c/ism_pulse_send.c",
                     self.root / "migration/c/ism_pulse_send.h",
                     self.root / "shell/pulse_send_adapter.c",
                     self.root / "shell/msquic_runtime.c",
                     self.root / "shell/ism_event_queue.c",
                     self.root / "migration/c/pulse_send_runtime_smoke.c",
                     self.output / "libism_pulse_send.a"):
            with self.subTest(path=path):
                before = path.read_text()
                path.write_text("changed")
                with self.assertRaisesRegex(ValueError, "Stale or changed"):
                    self.run_check()
                path.write_text(before)

    def test_wrong_target_abi_lock_or_incomplete_manifest_fails(self):
        import copy
        import json
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")
        for change, message in (("abi", "ABI version"), ("lock", "lock mismatch"),
                                ("products", "Incomplete"), ("sources", "Incomplete")):
            report = copy.deepcopy(self.report)
            if change == "abi":
                report["abi"] = 2
            elif change == "lock":
                report["lock"]["FSTAR_COMMIT"] = "wrong"
            else:
                report[change].pop(next(iter(report[change])))
            self.manifest.write_text(json.dumps(report))
            with self.assertRaisesRegex(ValueError, message):
                self.run_check()

    def test_archive_rejects_extra_members_and_unimplemented_box_shims(self):
        with patch("check_send_artifacts.subprocess.check_output", return_value="mock_box.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                send_checks.check_archive(self.output)
        members = "DNS_Migration_PulseSend.o\nism_pulse_send.o\n"
        for symbol in ("Pulse_Lib_Box_alloc", "Pulse_Lib_Reference_op_Bang", "__wrap_calloc"):
            with patch("check_send_artifacts.subprocess.check_output", return_value=members), \
                 patch("check_stream_artifacts.undefined_symbols", return_value={symbol}):
                with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                    send_checks.check_archive(self.output)

    def test_archive_allows_reviewed_allocator_and_generated_dependencies(self):
        with patch("check_send_artifacts.subprocess.check_output",
                   side_effect=["DNS_Migration_PulseSend.o\nism_pulse_send.o\n",
                                "\n".join("0000 T " + name for name in send_checks.GUARDED_INGRESS_EXPORTS)]), \
             patch("check_stream_artifacts.undefined_symbols", return_value={
                 "calloc", "malloc", "free", "printf", "exit", "DNS_Migration_PulseSend_create_slot"}):
            send_checks.check_archive(self.output)

    def test_send_archive_rejects_ingress_helper_exports(self):
        members = "DNS_Migration_PulseSend.o\nism_pulse_send.o\n"
        for symbol in ("DNS_Migration_PulseSend_ingress_target",
                       "DNS_Migration_PulseSend_guarded_ingress_result",
                       "handle_authenticated_stream_fragment", "fragment_result",
                       "ingress_target", "guarded_ingress_result",
                       "DNS_Migration_PulseIngress_handle_authenticated_stream_fragment"):
            with patch("check_send_artifacts.subprocess.check_output",
                       side_effect=[members, "0000 T " + symbol]), \
                 patch("check_stream_artifacts.undefined_symbols", return_value=set()):
                with self.assertRaisesRegex(ValueError, "exclude ingress helpers"):
                    send_checks.check_archive(self.output)

    def test_send_archive_requires_guarded_ingress_exports(self):
        for missing in send_checks.GUARDED_INGRESS_EXPORTS:
            exports = "\n".join("0000 T " + name for name in send_checks.GUARDED_INGRESS_EXPORTS - {missing})
            with patch("check_send_artifacts.subprocess.check_output",
                       side_effect=["DNS_Migration_PulseSend.o\nism_pulse_send.o\n", exports]), \
                 patch("check_stream_artifacts.undefined_symbols", return_value=set()):
                with self.assertRaisesRegex(ValueError, "lacks guarded ingress"):
                    send_checks.check_archive(self.output)

    def test_runtime_selection_requires_each_boundary_and_rejects_legacy_completion(self):
        selected = [
            {"ism_pulse_shell_send_find", "ism_pulse_shell_send_open", "ism_pulse_shell_send_close", "ism_pulse_shell_send_locked"},
            {"ism_pulse_send_create", "ism_pulse_send_load_table", "ism_pulse_send_begin", "ism_pulse_send_finish",
             "ism_pulse_send_table_apply", "ism_pulse_send_destroy"},
            {"ism_pulse_shell_send_begin", "ism_pulse_shell_send_finish"},
            {"ism_msquic_adapter_capture_send", "ism_shell_event_queue_enqueue_send_notification",
             "ism_msquic_adapter_on_send_notification"},
            {"ism_msquic_adapter_on_send_notification"},
        ]
        send_checks.check_selection(*selected)
        guarded = [group.copy() for group in selected]
        guarded[0].add("ism_pulse_shell_send_ingress")
        guarded[1] |= {"ism_pulse_send_ingress", "ism_pulse_send_check_input", "ism_pulse_ingress_abi_version",
                       "ism_pulse_ingress_phase_code", "ism_pulse_ingress_reject_empty_fin"}
        guarded[3].add("ism_pulse_shell_send_check_input")
        send_checks.check_selection(*guarded, guarded=True)
        for index, name in ((0, "ism_pulse_shell_send_ingress"), (1, "ism_pulse_send_ingress"),
                            (1, "ism_pulse_send_check_input"), (1, "ism_pulse_ingress_abi_version"),
                            (1, "ism_pulse_ingress_phase_code"), (1, "ism_pulse_ingress_reject_empty_fin"),
                            (3, "ism_pulse_shell_send_check_input")):
            wrong = [group.copy() for group in guarded]
            wrong[index].remove(name)
            with self.assertRaisesRegex(ValueError, "incomplete"):
                send_checks.check_selection(*wrong, guarded=True)
        for index in range(5):
            wrong = [group.copy() for group in guarded]
            wrong[index].add("DNS_Migration_PulseSend_ingress_while_pending")
            with self.assertRaisesRegex(ValueError, "generated entry point"):
                send_checks.check_selection(*wrong, guarded=True)
        for index in range(5):
            for symbol in send_checks.GUARDED_INGRESS_EXPORTS:
                wrong = [group.copy() for group in selected]
                wrong[index].add(symbol)
                with self.assertRaisesRegex(ValueError, "exclude guarded ingress"):
                    send_checks.check_selection(*wrong)
        for index, symbols in enumerate(selected):
            for symbol in symbols:
                wrong = [group.copy() for group in selected]
                wrong[index].remove(symbol)
                with self.assertRaisesRegex(ValueError, "incomplete"):
                    send_checks.check_selection(*wrong)
        for index in range(1, 5):
            for symbol in ("ism_shell_dispatch_response_send_finished", "ism_msquic_adapter_on_send_complete",
                           "ism_shell_event_queue_enqueue_send_complete",
                           "DNS_ShellBoundary_dispatch_response_send_finished_via_scheduler",
                           "DNS_ShellResponseBoundary_complete_response_send_for_stream"):
                wrong = [group.copy() for group in selected]
                wrong[index].add(symbol)
                with self.assertRaisesRegex(ValueError, "legacy completion"):
                    send_checks.check_selection(*wrong)


class WorkerHandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-worker-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in worker_checks.SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in worker_checks.PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
            sources={name: digest(self.root / name) for name in worker_checks.SOURCES},
            products={name: digest(self.output / name) for name in worker_checks.PRODUCTS})
        self.manifest = self.output / worker_checks.MANIFEST
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_worker_artifacts.check_archive"):
            return validate(self.root, self.output, target, **worker_checks.options())

    def test_matching_worker_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_worker_bridge_schema_or_archive_fails(self):
        for name in ("migration/c/ism_pulse_worker_everparse.c", "everparse/DNSProtocol.3d",
                     "migration/c/ism_pulse_worker_validator.h", "Containerfile",
                     "Containerfile.lowstar", "Containerfile.candidate",
                     "shell/pulse_worker_adapter.c", "shell/ism_shell.c",
                     "migration/c/legacy_shell_oracle.c"):
            path = self.root / name
            before = path.read_text()
            path.write_text("changed")
            with self.assertRaisesRegex(ValueError, "Stale or changed"):
                self.run_check()
            path.write_text(before)
        (self.output / "libism_pulse_worker.a").write_text("changed")
        with self.assertRaisesRegex(ValueError, "Stale or changed"):
            self.run_check()

    def test_wrong_target_or_missing_product_fails(self):
        import json
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")
        del self.report["products"][worker_checks.PRODUCTS[0]]
        self.manifest.write_text(json.dumps(self.report))
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.run_check()

    def test_archive_requires_real_worker_and_external_callback(self):
        members = "DNS_Migration_PulseWorkerQuestion.o\nDNS_Migration_PulseWorkerMinimal.o\nDNS_Migration_PulseWorkerReady.o\nism_pulse_worker.o\n"
        exports = "\n".join("0000 T " + name for name in worker_checks.EXPORTS)
        def output(args, **kwargs):
            return members if args[0] == "ar" else exports
        with patch("check_worker_artifacts.subprocess.check_output", side_effect=output), \
                patch("check_stream_artifacts.undefined_symbols", return_value={"ism_pulse_worker_validate_question", worker_checks.DISPATCH}):
            worker_checks.check_archive(self.output)
        with patch("check_worker_artifacts.subprocess.check_output", side_effect=output), \
                patch("check_stream_artifacts.undefined_symbols", return_value=set()):
            with self.assertRaisesRegex(ValueError, "Missing worker validator"):
                worker_checks.check_archive(self.output)
        with patch("check_worker_artifacts.subprocess.check_output", side_effect=output), \
                patch("check_stream_artifacts.undefined_symbols", return_value={"ism_pulse_worker_validate_question"}):
            with self.assertRaisesRegex(ValueError, "extracted dispatcher"):
                worker_checks.check_archive(self.output)
        exports += "\n0000 T ism_pulse_worker_validate_question"
        with patch("check_worker_artifacts.subprocess.check_output", side_effect=output), \
                patch("check_stream_artifacts.undefined_symbols", return_value={"ism_pulse_worker_validate_question", worker_checks.DISPATCH}):
            with self.assertRaisesRegex(ValueError, "exports"):
                worker_checks.check_archive(self.output)

    def test_archive_rejects_test_members_and_missing_primitives(self):
        with patch("check_worker_artifacts.subprocess.check_output", return_value="test_validator.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                worker_checks.check_archive(self.output)
        members = "DNS_Migration_PulseWorkerQuestion.o\nDNS_Migration_PulseWorkerMinimal.o\nDNS_Migration_PulseWorkerReady.o\nism_pulse_worker.o\n"
        with patch("check_worker_artifacts.subprocess.check_output", return_value=members), \
                patch("check_stream_artifacts.undefined_symbols", return_value={
                    "ism_pulse_worker_validate_question", worker_checks.DISPATCH, "Pulse_Lib_Reference_op_Bang"}):
            with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                worker_checks.check_archive(self.output)

    def test_archive_rejects_missing_header_object_or_export(self):
        old_members = "DNS_Migration_PulseWorkerQuestion.o\nism_pulse_worker.o\n"
        with patch("check_worker_artifacts.subprocess.check_output", return_value=old_members):
            with self.assertRaisesRegex(ValueError, "archive members"):
                worker_checks.check_archive(self.output)
        members = old_members + "DNS_Migration_PulseWorkerMinimal.o\nDNS_Migration_PulseWorkerReady.o\n"
        for missing in ("ism_pulse_worker_dispatch", worker_checks.DISPATCH,
                        "ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror",
                        "DNS_Migration_PulseWorkerMinimal_prepare_error_response",
                        "DNS_Migration_PulseWorkerMinimal_prepare_empty_noerror_response"):
            exports = "\n".join("0000 T " + name for name in worker_checks.EXPORTS - {missing})
            def output(args, **kwargs):
                return members if args[0] == "ar" else exports
            with patch("check_worker_artifacts.subprocess.check_output", side_effect=output), \
                    patch("check_stream_artifacts.undefined_symbols", return_value={"ism_pulse_worker_validate_question", worker_checks.DISPATCH}):
                with self.assertRaisesRegex(ValueError, "exports"):
                    worker_checks.check_archive(self.output)

    def test_bridge_requires_actual_wrapper_without_test_dependencies(self):
        worker_checks.check_bridge({"DnsprotocolCheckDnsUncompressedQuestion"})
        with self.assertRaisesRegex(ValueError, "Missing EverParse"):
            worker_checks.check_bridge(set())
        with self.assertRaisesRegex(ValueError, "Unexpected EverParse"):
            worker_checks.check_bridge({"DnsprotocolCheckDnsUncompressedQuestion", "test_validator"})

    def test_worker_selection_requires_each_boundary(self):
        selected = [
            {"ism_pulse_shell_worker_prepare", "ism_pulse_shell_worker_prepare_error",
             "ism_pulse_shell_worker_prepare_empty_noerror"},
            {"ism_pulse_worker_dispatch", "ism_pulse_worker_abi_version", "ism_pulse_table_snapshot"},
            {"ism_shell_dispatch_ready_stream_validated_minimal_response"},
            {"ism_msquic_adapter_prepare_ready_response"},
            {"DnsprotocolCheckDnsUncompressedQuestion"},
        ]
        worker_checks.check_selection(*selected)
        for symbol in ("ism_pulse_table_find", "ism_pulse_table_apply", "ism_pulse_worker_prepare",
                       "ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror"):
            wrong = [set(value) for value in selected]
            wrong[1].add(symbol)
            with self.assertRaisesRegex(ValueError, "bypasses"):
                worker_checks.check_selection(*wrong)
        for index, symbols in enumerate(selected):
            for symbol in symbols:
                wrong = [set(value) for value in selected]
                wrong[index].remove(symbol)
                with self.assertRaises(ValueError):
                    worker_checks.check_selection(*wrong)
        for index in range(4):
            for symbol in ("DNS_ShellBoundary_shell_phase_code",
                           "DNS_ShellResponseBoundary_prepare_response_send_for_stream",
                           "DNS_ShellBoundary_process_ready_stream_for_validated_minimal_response",
                           "DNS_ShellBoundary_dispatch_ready_stream_for_validated_minimal_response_via_scheduler",
                           "DNS_ShellBoundary_process_ready_stream_for_response",
                           "DNS_ShellBoundary_process_ready_stream_for_empty_response",
                           "DNS_ShellBoundary_dispatch_ready_stream_for_response_via_scheduler",
                           "DNS_ShellBoundary_dispatch_ready_stream_for_empty_response_via_scheduler"):
                wrong = [set(value) for value in selected]
                wrong[index].add(symbol)
                with self.assertRaisesRegex(ValueError, "legacy worker path"):
                    worker_checks.check_selection(*wrong)
        selected[4].add("test_validator")
        with self.assertRaisesRegex(ValueError, "Unexpected EverParse"):
            worker_checks.check_selection(*selected)
        for symbol in ("ism_pulse_table_find", "ism_pulse_table_apply", "ism_pulse_worker_prepare",
                       "ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror"):
            wrong = [set(value) for value in selected]
            wrong[1].add(symbol)
            with self.assertRaisesRegex(ValueError, "bypasses"):
                worker_checks.check_selection(*wrong)


class IngressHandoffTests(unittest.TestCase):
    def setUp(self):
        import json
        self.temp = tempfile.TemporaryDirectory(prefix="ism-ingress-handoff-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.output = self.root / "output"
        self.output.mkdir()
        for name in ingress_checks.SOURCES:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("test source")
        (self.root / "migration/toolchain.lock").write_text(LOCK.read_text())
        for name in ingress_checks.PRODUCTS:
            (self.output / name).write_text("test product")
        self.report = dict(abi=1, c_target="test-target", lock=read_lock(LOCK),
            sources={name: digest(self.root / name) for name in ingress_checks.SOURCES},
            products={name: digest(self.output / name) for name in ingress_checks.PRODUCTS})
        self.manifest = self.output / ingress_checks.MANIFEST
        self.manifest.write_text(json.dumps(self.report))

    def run_check(self, target="test-target"):
        with patch("check_ingress_artifacts.check_archive"):
            return validate(self.root, self.output, target, **ingress_checks.options())

    def test_matching_manifest_passes(self):
        self.assertEqual(self.run_check()["abi"], 1)

    def test_changed_sources_and_products_fail(self):
        for base, names in ((self.root, ingress_checks.SOURCES), (self.output, ingress_checks.PRODUCTS)):
            for name in names:
                if name == "migration/toolchain.lock":
                    continue
                with self.subTest(name=name):
                    path = base / name
                    before = path.read_text()
                    path.write_text("changed")
                    with self.assertRaisesRegex(ValueError, "Stale or changed"):
                        self.run_check()
                    path.write_text(before)

    def test_wrong_target_abi_lock_or_missing_entry_fails(self):
        import copy
        import json
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            self.run_check("foreign-target")
        for change in ("abi", "lock", "sources", "products"):
            report = copy.deepcopy(self.report)
            if change == "abi":
                report["abi"] = 2
            elif change == "lock":
                report["lock"]["FSTAR_COMMIT"] = "wrong"
            else:
                report[change].pop(next(iter(report[change])))
            self.manifest.write_text(json.dumps(report))
            with self.assertRaises(ValueError):
                self.run_check()

    def test_archive_rejects_members_runtime_shims_and_missing_exports(self):
        with patch("check_ingress_artifacts.subprocess.check_output", return_value="mock_runtime.o\n"):
            with self.assertRaisesRegex(ValueError, "archive members"):
                ingress_checks.check_archive(self.output)
        members = "DNS_Migration_PulseIngress.o\nism_pulse_ingress.o\n"
        with patch("check_ingress_artifacts.subprocess.check_output", return_value=members), \
                patch("check_stream_artifacts.undefined_symbols", return_value={"Pulse_Lib_Reference_op_Bang"}):
            with self.assertRaisesRegex(ValueError, "runtime dependencies"):
                ingress_checks.check_archive(self.output)
        for missing in ingress_checks.EXPORTS:
            exports = "\n".join("0000 T " + name for name in ingress_checks.EXPORTS - {missing})
            with patch("check_ingress_artifacts.subprocess.check_output", side_effect=[members, exports]), \
                    patch("check_stream_artifacts.undefined_symbols", return_value=set()):
                with self.assertRaisesRegex(ValueError, "exports"):
                    ingress_checks.check_archive(self.output)

    def test_expected_archive_passes(self):
        members = "DNS_Migration_PulseIngress.o\nism_pulse_ingress.o\n"
        exports = "\n".join("0000 T " + name for name in ingress_checks.EXPORTS)
        with patch("check_ingress_artifacts.subprocess.check_output", side_effect=[members, exports]), \
                patch("check_stream_artifacts.undefined_symbols", return_value=ingress_checks.WRAPPERS | {"memcpy"}):
            ingress_checks.check_archive(self.output)
        for missing in ingress_checks.WRAPPERS:
            with patch("check_ingress_artifacts.subprocess.check_output", side_effect=[members, exports]), \
                    patch("check_stream_artifacts.undefined_symbols", return_value=ingress_checks.WRAPPERS - {missing}):
                with self.assertRaisesRegex(ValueError, "ingress wrappers"):
                    ingress_checks.check_archive(self.output)

    def test_combined_selection_requires_each_call_boundary(self):
        selected = [
            {"ism_pulse_ingress_combined", "ism_pulse_shell_send_locked"},
            {"ism_pulse_ingress_fragment", "ism_pulse_ingress_abi_version", "ism_pulse_ingress_reject_empty_fin"},
            {"ism_shell_event_queue_enqueue_authenticated_stream_fragment"},
            {"ism_shell_on_authenticated_stream_fragment", "ism_msquic_adapter_prepare_ready_response"},
        ]
        ingress_checks.check_selection(*selected)
        for index, names in enumerate(selected):
            for name in names:
                missing = [set(s) for s in selected]
                missing[index].remove(name)
                with self.assertRaisesRegex(ValueError, "incomplete"):
                    ingress_checks.check_selection(*missing)
        for index, name in ((0, "ism_pulse_ingress_data"), (0, "ism_pulse_ingress_fin"),
                            (1, "ism_pulse_stream_data"), (1, "ism_pulse_stream_fin"),
                            (2, "ism_shell_event_queue_enqueue_authenticated_stream_bytes"),
                            (2, "ism_shell_event_queue_enqueue_authenticated_stream_fin"),
                            (3, "DNS_ShellBoundary_dispatch_authenticated_stream_data")):
            wrong = [set(s) for s in selected]
            wrong[index].add(name)
            with self.assertRaisesRegex(ValueError, "separate data or FIN"):
                ingress_checks.check_selection(*wrong)


class RuntimeIndependenceTests(unittest.TestCase):
    def test_rust_runtime_rejects_missing_guards_and_mixed_providers(self):
        required = (runtime_checks.REQUIRED - {"ism_pulse_stream_data"}) | {
            "ism_pulse_ingress_fragment", "ism_pulse_ingress_abi_version", "ism_pulse_ingress_phase_code",
            "ism_pulse_ingress_reject_empty_fin", "ism_pulse_shell_send_ingress", "ism_pulse_shell_send_check_input",
            "ism_pulse_send_ingress", "ism_pulse_send_check_input", "ism_rust_ingress_while_pending",
            "ism_rust_pending_fragment"}
        runtime_checks.check_symbols(required, guarded=True, rust=True)
        for name in required:
            with self.assertRaisesRegex(ValueError, "missing"):
                runtime_checks.check_symbols(required - {name}, guarded=True, rust=True)
        for name in ("DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
                     "DNS_Migration_PulseSend_ingress_while_pending", "ism_pulse_stream_data", "ism_pulse_stream_fin", "DNS_ShellBoundary", "ism_parser_parse"):
            with self.assertRaises(ValueError):
                runtime_checks.check_symbols(required | {name}, guarded=True, rust=True)
        with self.assertRaisesRegex(ValueError, "requires guarded"):
            runtime_checks.check_symbols(required, ingress=True, rust=True)
        with self.assertRaisesRegex(ValueError, "contains Rust"):
            runtime_checks.check_symbols(required, guarded=True)

    def test_guarded_runtime_requires_both_adapters_and_input_check(self):
        required = (runtime_checks.REQUIRED - {"ism_pulse_stream_data"}) | {
            "ism_pulse_ingress_fragment", "DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_dispatch_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_reject_empty_fin", "ism_pulse_ingress_reject_empty_fin",
            "ism_pulse_ingress_phase_code", "DNS_Migration_PulseIngress_shell_phase_code",
            "ism_pulse_shell_send_ingress", "ism_pulse_shell_send_check_input",
            "ism_pulse_send_ingress", "ism_pulse_send_check_input", "DNS_Migration_PulseSend_ingress_while_pending"}
        runtime_checks.check_symbols(required, guarded=True)
        for name in required:
            with self.assertRaisesRegex(ValueError, "missing"):
                runtime_checks.check_symbols(required - {name}, guarded=True)

    def test_combined_runtime_requires_wrapper_without_separate_stream(self):
        required = (runtime_checks.REQUIRED - {"ism_pulse_stream_data"}) | {
            "ism_pulse_ingress_fragment", "DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_dispatch_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_reject_empty_fin", "ism_pulse_ingress_reject_empty_fin"}
        runtime_checks.check_symbols(required, ingress=True)
        for name in required:
            with self.assertRaisesRegex(ValueError, "missing"):
                runtime_checks.check_symbols(required - {name}, ingress=True)
        for name in ("ism_pulse_stream_data", "ism_pulse_stream_fin",
                     "DNS_Migration_PulseStream_handle_stream_data",
                     "DNS_Migration_PulseStream_dispatch_authenticated_stream_data"):
            with self.assertRaisesRegex(ValueError, "separate stream"):
                runtime_checks.check_symbols(required | {name}, ingress=True)

    def test_neutral_dependencies_pass(self):
        runtime_checks.check_dependencies("runtime.o: shell/ism_shell.c \\\n shell/ism_shell_neutral.h migration/c/ism_pulse_send.h")
        runtime_checks.check_dependencies("bridge.o: migration/c/ism_pulse_worker_everparse.c generated/everparse/DNSProtocolWrapper.h")

    def test_legacy_dependencies_fail(self):
        for name in ("dist/DNS_ShellBoundary.h", "dist/internal/DNS_Protocol.h",
                     "dist/DNS_ShellResponseBoundary.h", "shell/link_krml_compat_stubs.c"):
            with self.assertRaisesRegex(ValueError, "legacy dependency"):
                runtime_checks.check_dependencies("runtime.o: shell/ism_shell.c " + name)

    def test_incomplete_dependencies_fail(self):
        for content in ("", "runtime.o:", "shell/ism_shell.c"):
            with self.assertRaisesRegex(ValueError, "incomplete"):
                runtime_checks.check_dependencies(content)

    def test_runtime_requires_actual_boundaries(self):
        required = runtime_checks.REQUIRED | {"DNS_Migration_PulseStream_dispatch_authenticated_stream_data",
                                              "DNS_Migration_PulseStream_dispatch_authenticated_stream_fin"}
        runtime_checks.check_symbols(required)
        for missing in required:
            with self.assertRaisesRegex(ValueError, "missing"):
                runtime_checks.check_symbols(required - {missing})

    def test_minimal_binaries_reject_parser_helpers(self):
        for name in ("Prims_op_Addition", "FStar_UInt32_v", "FStar_UInt16_uint_to_t", "FStar_Int_mul",
                     "ism_parser_parse", "parser_support.c", "link_krml_compat_stubs.c"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "parser helper"):
                runtime_checks.check_symbols(runtime_checks.REQUIRED | {name})
            with patch("check_retired_security.subprocess.check_output", return_value=f"0001 T main\nU {name}\n"):
                with self.assertRaisesRegex(ValueError, "parser helper"):
                    retired_security.check_binary("smoke")

    def test_linked_legacy_objects_fail(self):
        for prefix in runtime_checks.FORBIDDEN:
            with self.assertRaisesRegex(ValueError, "legacy dependency"):
                runtime_checks.check_symbols(runtime_checks.REQUIRED | {prefix + "test"})


if __name__ == "__main__":
    unittest.main()
