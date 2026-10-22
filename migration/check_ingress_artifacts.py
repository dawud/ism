"""Check the standalone ingress archive and its source manifest."""

import argparse
from pathlib import Path
import subprocess
import sys

import check_stream_artifacts as shared

SOURCES = (
    "Makefile", "migration/candidate.mk", "migration/ingress.mk",
    "migration/toolchain.lock", "migration/check_toolchain.py",
    "migration/check_stream_artifacts.py", "migration/check_ingress_artifacts.py",
    "src/transport/DNS.QUIC.StreamModel.fst", "src/transport/DNS.QUIC.StreamModel.Tests.fst",
    "src/transport/DNS.QUIC.MsQuicIngress.fst",
    "migration/DNS.Migration.PulseStream.fst", "migration/DNS.Migration.PulseStream.Tests.fst",
    "migration/DNS.Migration.PulseIngress.fst", "migration/DNS.Migration.PulseIngress.Tests.fst",
    "migration/c/ism_pulse_stream.h", "migration/c/pulse_phase_decode.h",
    "migration/c/ism_pulse_ingress.h", "migration/c/ism_pulse_ingress.c",
    "migration/c/pulse_ingress_smoke.c", "migration/tests/test_checks.py",
)
PRODUCTS = ("DNS_Migration_PulseIngress.c", "DNS_Migration_PulseIngress.h",
            "DNS_Migration_PulseIngress.o", "ism_pulse_ingress.o", "libism_pulse_ingress.a")
MANIFEST = "ingress-manifest.json"
EXPORTS = {"DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
           "ism_pulse_ingress_fragment", "ism_pulse_ingress_abi_version"}


def check_archive(directory):
    archive = directory / "libism_pulse_ingress.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != ["DNS_Migration_PulseIngress.o", "ism_pulse_ingress.o"]:
        raise ValueError("Unexpected ingress archive members.")
    allowed = {"DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
               "memcpy", "memmove", "memset", "__stack_chk_fail"}
    unexpected = shared.undefined_symbols(archive) - allowed
    if unexpected:
        raise ValueError("Unexpected ingress runtime dependencies: " + str(sorted(unexpected)))
    output = subprocess.check_output(["nm", "-g", "--defined-only", str(archive)], text=True)
    exported = {line.split()[-1] for line in output.splitlines() if len(line.split()) == 3}
    if exported != EXPORTS:
        raise ValueError("Unexpected ingress exports.")


def options():
    return dict(sources=SOURCES, products=PRODUCTS, manifest=MANIFEST, archive_check=check_archive)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("record", "check"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--cc", default="cc")
    args = parser.parse_args()
    try:
        target = shared.target(args.cc)
        if args.mode == "record":
            shared.record(args.root, args.directory, target, **options())
        shared.validate(args.root, args.directory, target, **options())
        print("Ingress artifact checks passed: " + str(args.directory / MANIFEST))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print("Ingress artifact checks failed: " + str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
