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
    "src/transport/DNS.QUIC.MsQuicIngress.fst", "src/transport/DNS.QUIC.StreamMapping.fst",
    "src/concurrency/DNS.ShellBoundary.fst", "src/concurrency/DNS.ShellScheduler.fst",
    "migration/c/pulse_phase_encode.h",
    "migration/DNS.Migration.PulseStream.fst", "migration/DNS.Migration.PulseStream.Tests.fst",
    "migration/DNS.Migration.PulseIngress.fst", "migration/DNS.Migration.PulseIngress.Tests.fst",
    "migration/c/ism_pulse_stream.h", "migration/c/pulse_phase_decode.h",
    "migration/c/ism_pulse_ingress.h", "migration/c/ism_pulse_ingress.c",
    "migration/c/pulse_ingress_smoke.c", "migration/tests/test_checks.py",
    "migration/c/pulse_ingress_runtime_smoke.c", "migration/runtime.mk",
    "migration/check_runtime_independence.py", "shell/everparse_error.c",
    "shell/pulse_stream_adapter.h", "shell/pulse_stream_adapter.c",
    "shell/ism_shell.h", "shell/ism_shell.c", "shell/ism_shell_types.h", "shell/ism_shell_neutral.h",
    "shell/ism_event_queue.h", "shell/ism_event_queue.c",
    "shell/msquic_runtime.h", "shell/msquic_runtime.c",
)
PRODUCTS = ("DNS_Migration_PulseIngress.c", "DNS_Migration_PulseIngress.h",
            "DNS_Migration_PulseIngress.o", "ism_pulse_ingress.o", "libism_pulse_ingress.a")
MANIFEST = "ingress-manifest.json"
WRAPPERS = {"DNS_Migration_PulseIngress_dispatch_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_shell_phase_code", "DNS_Migration_PulseIngress_reject_empty_fin"}
EXPORTS = WRAPPERS | {"DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
                      "ism_pulse_ingress_fragment", "ism_pulse_ingress_abi_version",
                      "ism_pulse_ingress_phase_code", "ism_pulse_ingress_reject_empty_fin"}


def check_archive(directory):
    archive = directory / "libism_pulse_ingress.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != ["DNS_Migration_PulseIngress.o", "ism_pulse_ingress.o"]:
        raise ValueError("Unexpected ingress archive members.")
    symbols = shared.undefined_symbols(archive)
    unexpected = symbols - WRAPPERS - {"memcpy", "memmove", "memset", "__stack_chk_fail"}
    if unexpected:
        raise ValueError("Unexpected ingress runtime dependencies: " + str(sorted(unexpected)))
    output = subprocess.check_output(["nm", "-g", "--defined-only", str(archive)], text=True)
    exported = {line.split()[-1] for line in output.splitlines() if len(line.split()) == 3}
    if exported != EXPORTS:
        raise ValueError("Unexpected ingress exports.")
    if not WRAPPERS <= symbols:
        raise ValueError("The adapter must call the extracted ingress wrappers.")


def options():
    return dict(sources=SOURCES, products=PRODUCTS, manifest=MANIFEST, archive_check=check_archive)


def check_selection(shell, adapter, runtime, queue):
    requirements = (
        (shell, {"ism_pulse_ingress_combined", "ism_pulse_shell_send_locked"}),
        (adapter, {"ism_pulse_ingress_fragment", "ism_pulse_ingress_abi_version",
                   "ism_pulse_ingress_reject_empty_fin"}),
        (runtime, {"ism_shell_event_queue_enqueue_authenticated_stream_fragment"}),
        (queue, {"ism_shell_on_authenticated_stream_fragment", "ism_msquic_adapter_prepare_ready_response"}),
    )
    for symbols, required in requirements:
        if not required <= symbols:
            raise ValueError("Combined ingress selection is incomplete.")
    separate = {"ism_pulse_stream_data", "ism_pulse_stream_fin",
                "ism_pulse_stream_abi_version"}
    if separate & (shell | adapter | runtime | queue) or \
            {"ism_pulse_ingress_data", "ism_pulse_ingress_fin"} & shell or \
            {"ism_shell_event_queue_enqueue_authenticated_stream_bytes",
             "ism_shell_event_queue_enqueue_authenticated_stream_fin"} & runtime or \
            any(name.startswith("DNS_ShellBoundary_dispatch_authenticated_stream_")
                for name in shell | adapter | runtime | queue):
        raise ValueError("Combined ingress selection includes a separate data or FIN path.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("record", "check", "selection"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--directory", type=Path)
    for name in ("object", "adapter", "runtime", "queue"):
        parser.add_argument("--" + name, type=Path)
    parser.add_argument("--cc", default="cc")
    args = parser.parse_args()
    try:
        if args.mode == "selection":
            objects = [getattr(args, name) for name in ("object", "adapter", "runtime", "queue")]
            if any(path is None for path in objects):
                raise ValueError("All four selection objects are required.")
            check_selection(*(shared.undefined_symbols(path) for path in objects))
            print("Combined ingress selection passed.")
            return 0
        if args.directory is None:
            raise ValueError("--directory is required")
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
