"""Test Rust ingress once, then rebuild guarded Pulse C from the same commit."""

import argparse
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

from check_runtime_independence import check_symbols
from check_rust_ci import BINS, ROOT, check_log
from check_toolchain import read_lock, require


def check_runtime(work, log, rust):
    version = read_lock(work / "migration/toolchain.lock")["FSTAR_VERSION"]
    if rust:
        base = f"dist/exploration-{version}/"
        check_log(log, base)
        directory = Path(base) / "rust-runtime"
    else:
        directory = Path(f"dist/pulse-{version}/runtime")
    lines = set(log.splitlines())
    require("Runtime dependency checks passed." in lines, "The runtime dependency check did not pass.")
    for name in BINS:
        binary = directory / (name + "-smoke")
        command = str(binary)
        if name == "stream":
            command += " shell/msquic_loopback_cert.pem shell/msquic_loopback_key.pem"
        require(command in lines, f"The log lacks the test command for {binary}.")
        output = subprocess.check_output(["nm", "-a", "--defined-only", work / binary], text=True)
        symbols = {line.split()[-1] for line in output.splitlines() if line.strip()}
        check_symbols(symbols, guarded=True, rust=rust)


def run_build(snapshot, rust):
    image, target = ("rust-runtime", "pulse-rust-runtime-check") if rust else ("latest", "check")
    print(f"Running {target} in {image}.", flush=True)
    with tempfile.TemporaryDirectory(prefix="ism-rollback-") as directory:
        work = Path(directory)
        with zipfile.ZipFile(io.BytesIO(snapshot)) as archive:
            archive.extractall(work)
        result = subprocess.run(
            ["podman", "run", "--rm", "--pull=never", "--network=none", "--timeout=3600",
             "--userns=keep-id", "-v", f"{work}:/workspace:Z", "-w", "/workspace",
             f"localhost/verified-dns-server:{image}", "make", "-j2", target],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        print(result.stdout, end="", flush=True)
        result.check_returncode()
        check_runtime(work, result.stdout, rust)


def rehearse(snapshot, pulse_only):
    success = True
    for rust in ([False] if pulse_only else [True, False]):
        label = "Rust experiment" if rust else "Pulse C rollback"
        try:
            run_build(snapshot, rust)
        except (OSError, ValueError, KeyError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
            print(f"{label} failed. {error}", file=sys.stderr)
            success = False
        else:
            print(f"{label} passed.", flush=True)
    return success


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pulse-only", action="store_true", help="Run only the clean Pulse C rebuild.")
    args = parser.parse_args()
    try:
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        print(f"Testing commit {commit}.", flush=True)
        snapshot = subprocess.check_output(["git", "archive", "--format=zip", commit], cwd=ROOT)
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"Cannot read the committed sources. {error}", file=sys.stderr)
        return 1
    return 0 if rehearse(snapshot, args.pulse_only) else 1


if __name__ == "__main__":
    sys.exit(main())
