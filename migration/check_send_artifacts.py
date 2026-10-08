"""Check the standalone Pulse send archive; this does not assert runtime selection."""

import argparse
from pathlib import Path
import subprocess
import sys

import check_stream_artifacts as shared

SOURCES = (
    "Makefile", "migration/candidate.mk", "migration/toolchain.lock",
    "migration/check_toolchain.py", "migration/check_stream_artifacts.py",
    "migration/check_send_artifacts.py",
    "src/transport/DNS.QUIC.StreamModel.fst", "src/transport/DNS.QUIC.TableModel.fst",
    "src/transport/DNS.QUIC.ResponseModel.fst",
    "migration/DNS.Migration.PulseStream.fst",
    "migration/DNS.Migration.PulseMultiplexer.fst",
    "migration/DNS.Migration.PulseMultiplexer.Tests.fst",
    "migration/DNS.Migration.PulseResponse.fst",
    "migration/DNS.Migration.PulseSend.fsti", "migration/DNS.Migration.PulseSend.fst",
    "migration/DNS.Migration.PulseSend.Tests.fst",
    "migration/DNS.Migration.PulseSend.Reservation.Tests.fst",
    "migration/DNS.Migration.PulseSend.Identity.Tests.fst",
    "migration/c/ism_pulse_stream.h", "migration/c/ism_pulse_table.h",
    "migration/c/pulse_phase_decode.h", "migration/c/pulse_response_ranges.h",
    "migration/c/ism_pulse_send.h", "migration/c/ism_pulse_send.c",
    "migration/c/pulse_send_smoke.c", "migration/c/pulse_send_abi_smoke.c",
)
PRODUCTS = ("DNS_Migration_PulseSend.c", "DNS_Migration_PulseSend.h",
            "DNS_Migration_PulseSend.o", "ism_pulse_send.o", "libism_pulse_send.a")
MANIFEST = "send-manifest.json"


def check_archive(directory):
    archive = directory / "libism_pulse_send.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != ["DNS_Migration_PulseSend.o", "ism_pulse_send.o"]:
        raise ValueError("Unexpected Pulse send archive members")
    allowed = {"DNS_Migration_PulseSend_" + name for name in (
        "create_slot", "destroy_slot", "reject_idle_notification", "begin_send",
        "inspect_pending", "find_while_pending", "allocate_while_pending", "close_other", "finish_send")}
    # Box allocation/free lower to the standard allocator; calloc may replace
    # malloc + initialization. printf/exit are generated unreachable-tag aborts.
    allowed |= {"malloc", "calloc", "free", "printf", "exit",
                "memcpy", "memmove", "memset", "__stack_chk_fail"}
    unexpected = shared.undefined_symbols(archive) - allowed
    if unexpected:
        raise ValueError("Unexpected Pulse send runtime dependencies: " + str(sorted(unexpected)))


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
        print("Pulse send standalone C artifact checked: " + str(args.directory / MANIFEST))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print("Pulse send artifact check failed: " + str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
