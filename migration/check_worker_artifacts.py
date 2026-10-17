"""Check the standalone Pulse worker archive and the EverParse bridge."""

import argparse
from pathlib import Path
import subprocess
import sys

import check_stream_artifacts as shared

SOURCES = (
    "Makefile", "Containerfile", "migration/candidate.mk", "migration/toolchain.lock",
    "migration/check_toolchain.py", "migration/check_stream_artifacts.py",
    "migration/check_worker_artifacts.py",
    "src/transport/DNS.QUIC.StreamModel.fst", "migration/DNS.Migration.PulseStream.fst",
    "src/concurrency/DNS.Worker.MinimalModel.fst",
    "src/concurrency/DNS.Worker.MinimalModel.Tests.fst",
    "src/concurrency/DNS.Worker.QuestionModel.fst",
    "src/concurrency/DNS.Worker.QuestionModel.Tests.fst",
    "migration/DNS.Migration.PulseWorkerMinimal.fst",
    "migration/DNS.Migration.PulseWorkerMinimal.Tests.fst",
    "migration/DNS.Migration.PulseWorkerQuestion.fst",
    "migration/DNS.Migration.PulseWorkerQuestion.Tests.fst",
    "migration/c/ism_pulse_worker.h", "migration/c/ism_pulse_worker.c",
    "migration/c/ism_pulse_worker_validator.h", "migration/c/ism_pulse_worker_everparse.c",
    "migration/c/pulse_response_ranges.h", "migration/c/pulse_worker_smoke.c",
    "migration/c/pulse_worker_cases.h", "migration/c/pulse_worker_everparse_smoke.c",
    "everparse/DNSProtocol.3d",
)
PRODUCTS = ("DNS_Migration_PulseWorkerQuestion.c", "DNS_Migration_PulseWorkerQuestion.h",
            "DNS_Migration_PulseWorkerQuestion.o", "ism_pulse_worker.o", "libism_pulse_worker.a")
MANIFEST = "worker-manifest.json"
EXPORTS = {
    "DNS_Migration_PulseWorkerQuestion_scan", "DNS_Migration_PulseWorkerQuestion_valid_id",
    "DNS_Migration_PulseWorkerQuestion_validate_request",
    "DNS_Migration_PulseWorkerQuestion_prepare_question_response",
    "DNS_Migration_PulseWorkerQuestion_prepare_validated_response",
    "ism_pulse_worker_abi_version", "ism_pulse_worker_prepare",
}


def check_archive(directory):
    archive = directory / "libism_pulse_worker.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != ["DNS_Migration_PulseWorkerQuestion.o", "ism_pulse_worker.o"]:
        raise ValueError("Unexpected Pulse worker archive members")
    symbols = shared.undefined_symbols(archive)
    if "ism_pulse_worker_validate_question" not in symbols:
        raise ValueError("Missing worker validator dependency")
    allowed = {"DNS_Migration_PulseWorkerQuestion_prepare_validated_response",
               "ism_pulse_worker_validate_question", "memcpy", "memmove", "memset", "__stack_chk_fail"}
    if symbols - allowed:
        raise ValueError("Unexpected Pulse worker runtime dependencies: " + str(sorted(symbols - allowed)))
    output = subprocess.check_output(["nm", "-g", "--defined-only", str(archive)], text=True)
    exported = {line.split()[-1] for line in output.splitlines() if len(line.split()) == 3}
    if exported != EXPORTS:
        raise ValueError("Unexpected Pulse worker exports: " + str(sorted(exported)))


def check_bridge(symbols):
    if "DnsprotocolCheckDnsUncompressedQuestion" not in symbols:
        raise ValueError("Missing EverParse wrapper dependency")
    if symbols - {"DnsprotocolCheckDnsUncompressedQuestion", "__stack_chk_fail"}:
        raise ValueError("Unexpected EverParse bridge dependencies")


def options():
    return dict(sources=SOURCES, products=PRODUCTS, manifest=MANIFEST, archive_check=check_archive)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("record", "check", "bridge"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--directory", type=Path)
    parser.add_argument("--object", type=Path)
    parser.add_argument("--cc", default="cc")
    args = parser.parse_args()
    try:
        if args.mode == "bridge":
            if args.object is None:
                raise ValueError("The object is required.")
            check_bridge(shared.undefined_symbols(args.object))
        else:
            if args.directory is None:
                raise ValueError("The directory is required.")
            target = shared.target(args.cc)
            if args.mode == "record":
                shared.record(args.root, args.directory, target, **options())
            shared.validate(args.root, args.directory, target, **options())
        print("Pulse worker artifacts passed.")
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print("Pulse worker artifact check failed: " + str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
