"""Check hosted CI evidence for the Rust experiment at the current commit."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

from check_toolchain import require

ROOT = Path(__file__).resolve().parents[1]
REPO = "dawud/ism"
JOBS = {
    "Pulse release, Low* baseline, and mixed comparisons": (
        "Test Low* proofs, extraction, C, and MsQuic",
        "Build the Pulse archives without stable F* inputs",
        "Test guarded ingress without the stable F* and KaRaMeL tools",
        "Run the Pulse release tests in a clean directory",
        "Check the worker and ingress archives against the Low* baseline",
        "Test C and live MsQuic with all seven Pulse lanes",
    ),
    "Pinned Pulse candidate (M1–M4)": (
        "Test migration gate checks",
        "Check inventory, Pulse proofs, and extracted C",
    ),
    "Test experimental Rust with live MsQuic callbacks": (
        "Run the Rust pilot, shell comparisons, and callback tests",
        "Save the Rust test evidence",
    ),
}
BINS = ("connection", "stream", "link", "ingress-runtime", "guarded-ingress-runtime",
        "worker-runtime", "send-runtime")
STREAM = "pulse-rust-stream/dns/migration_pulsestreamrust_dns_migration_pulseingressrust.rs"


def api(path, output=subprocess.PIPE):
    response = subprocess.run(["gh", "api", "--method", "GET", f"repos/{REPO}/actions/{path}"],
                              cwd=ROOT, stdout=output, check=True)
    if output == subprocess.PIPE:
        return json.loads(response.stdout)


def one(items, name):
    matches = [item for item in items if item["name"] == name]
    require(len(matches) == 1, f"Expected one result for {name}.")
    return matches[0]


def passed(item, label):
    require(item["status"] == "completed" and item["conclusion"] == "success",
            f"{label} did not pass ({item['status']}, {item['conclusion']}).")


def check_run(run, sha):
    require(run["head_sha"] == sha and run["path"] == ".github/workflows/verify.yml"
            and run["repository"]["full_name"] == REPO, "The run does not match the repository, workflow, and commit.")
    require(run["event"] in ("schedule", "workflow_dispatch"), "This event omits the Rust tests.")
    passed(run, "The workflow")
    run_id = run["id"]
    jobs = api(f"runs/{run_id}/attempts/{run['run_attempt']}/jobs?per_page=100")["jobs"]
    for name, steps in JOBS.items():
        job = one(jobs, name)
        require(job["head_sha"] == sha and job["run_id"] == run_id, f"The run or commit differs for {name}.")
        passed(job, name)
        for step in steps:
            passed(one(job["steps"], step), step)

    artifacts = api(f"runs/{run_id}/artifacts?per_page=100")["artifacts"]
    artifact = one(artifacts, "rust-runtime-" + sha)
    require(artifact["expired"] is False and artifact["size_in_bytes"] > 0, "The Rust archive expired or is empty.")
    require(artifact["workflow_run"]["id"] == run_id and artifact["workflow_run"]["head_sha"] == sha,
            "The Rust archive belongs to another run or commit.")
    rust_job = one(jobs, "Test experimental Rust with live MsQuic callbacks")
    require(artifact["created_at"] >= rust_job["started_at"], "The Rust archive predates the Rust job.")
    return artifact


def check_log(log, base):
    require("test result: FAILED" not in log, "The Rust log contains a failed test.")
    lines = set(log.splitlines())
    for line in (
        "Verified module: DNS.Migration.PulseShellBoundaryRef32",
        "Verified module: DNS.Migration.PulseIngressRust",
        "test tests::reference_and_value_match_capacity_rule ... ok",
        base + "pulse-rust/pulse-value-ffi-smoke",
        "Rust and Pulse C matched on 1020 data calls and 51 FIN calls.",
        "The Rust C interface matched every field and message byte.",
        "The Rust stream interface passed the C shell tests.",
        "Runtime dependency checks passed.",
        "Guarded ingress runtime tests passed. 133 comparisons.",
        "Rust processed the live query of 35 bytes with one FIN.",
    ):
        require(line in lines, f"The Rust log lacks {line!r}.")
    for test, result in (
        ("ingress-compare", "Pulse ingress checks passed: 6208 cases."),
        ("pending-compare", "Pulse guarded ingress: 1475 fragment and descriptor checks passed"),
        ("guarded-rust", "The guarded shell passed the combined ingress tests."),
    ):
        command = base + "pulse-rust-stream/" + test
        _, marker, after = log.partition(f"\n{command}\n")
        require(marker and result in after.splitlines(), f"The Rust log lacks a test result for {test}.")


def check_archive(archive, lock, reviewed):
    base = f"dist/exploration-{lock['FSTAR_VERSION']}/"
    runtime = base + "rust-runtime/"
    require(len(archive.namelist()) == len(set(archive.namelist())), "The archive contains duplicate paths.")

    def read(name):
        info = archive.getinfo(name)
        require(0 < info.file_size <= 64 * 1024 * 1024, f"Unexpected size for {name}.")
        return archive.read(info)

    check_log(read("rust-runtime.log").decode(errors="replace"), base)
    tools = json.loads(read(base + "rust-stream-oracle/toolchain.json"))
    require(tools["lock"] == lock and "commit=" + lock["FSTAR_COMMIT"] in tools["fstar"].splitlines()
            and tools["karamel"] == "KaRaMeL version: " + lock["KARAMEL_COMMIT"]
            and tools["selected_solver"] == lock["Z3_VERSION"], "The Rust build used a different toolchain.")
    require(b"host: x86_64-unknown-linux-gnu" in read(runtime + "rustc.txt").splitlines(),
            "The Rust compiler report lacks the expected host.")
    for name in ("stream", "ingress", "table", "send", "worker", "response"):
        directory = "multiplexer" if name == "table" else name
        path = base + f"rust-stream-oracle/pulse-{directory}/{name}-manifest.json"
        manifest = json.loads(read(path))
        require(manifest["provenance"] == tools and manifest["lock"] == lock
                and manifest["c_target"] == tools["c_target"]
                and f"libism_pulse_{name}.a" in manifest["products"],
                f"The C manifest for {name} differs from the Rust build.")
    for module in ("ref32", "value"):
        read(base + f"pulse-rust/dns/migration_pulseshellboundary{module}.rs")
    for directory in ("pulse-rust", "pulse-rust-stream"):
        require(b"ERROR translating" not in read(base + directory + "/rust-translation.log"),
                f"KaRaMeL reported an error for {directory}.")
    checksums = {}
    for line in read(runtime + "SHA256SUMS").decode().splitlines():
        digest, name = line.split("  ", 1)
        require(name not in checksums and re.fullmatch("[a-f0-9]{64}", digest), "Invalid checksum record.")
        checksums[name] = digest
    require(checksums[base + STREAM] == reviewed, "The generated module differs from the reviewed digest.")
    for name in [base + STREAM, *(runtime + binary + "-smoke" for binary in BINS)]:
        require(hashlib.sha256(read(name)).hexdigest() == checksums[name], f"Checksum mismatch for {name}.")


def review(run_id):
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()

    sha = git("rev-parse", "HEAD")
    if run_id is None:
        runs = api(f"workflows/verify.yml/runs?head_sha={sha}&per_page=100")["workflow_runs"]
        eligible = [r for r in runs if r["event"] in ("schedule", "workflow_dispatch")]
        if not eligible:
            state = api("workflows/verify.yml")["state"]
            raise ValueError(f"No scheduled or manual run for {sha}. Workflow state is {state}.")
        run_id = eligible[0]["id"]
    run = api(f"runs/{run_id}")
    require(run["id"] == run_id, "The run ID differs from the requested ID.")
    artifact = check_run(run, sha)
    lock = dict(line.split("=", 1) for line in git("show", sha + ":migration/toolchain.lock").splitlines()
                if line and not line.startswith("#"))
    reviewed, = re.findall(r"^PULSE_RUST_REVIEWED_SHA256 = ([a-f0-9]{64})$",
                           git("show", sha + ":Makefile"), re.M)
    with tempfile.TemporaryFile() as output:
        api(f"artifacts/{artifact['id']}/zip", output)
        output.seek(0)
        digest = hashlib.file_digest(output, "sha256").hexdigest()
        require("sha256:" + digest == artifact["digest"], "The Rust archive digest differs from GitHub.")
        output.seek(0)
        with zipfile.ZipFile(output) as archive:
            check_archive(archive, lock, reviewed)
    return {"commit": sha, "run": run["html_url"], "attempt": run["run_attempt"],
            "jobs": list(JOBS), "rust_archive": artifact["id"], "sha256": digest}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-id", type=int, help="Check a specific workflow run.")
    args = parser.parse_args()
    try:
        print(json.dumps(review(args.run_id), indent=2))
    except (OSError, KeyError, TypeError, ValueError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        print(f"Cannot establish hosted CI evidence. {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
