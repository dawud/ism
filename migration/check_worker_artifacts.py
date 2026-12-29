"""Check the standalone Pulse worker archive and the EverParse bridge."""

import argparse
from pathlib import Path
import subprocess
import sys

import check_stream_artifacts as shared

SOURCES = (
    *shared.SHELL_TYPE_SOURCES,
    "Makefile", "Containerfile", "Containerfile.lowstar", "Containerfile.candidate", "migration/candidate.mk", "migration/toolchain.lock",
    "migration/check_toolchain.py", "migration/check_stream_artifacts.py",
    "migration/check_worker_artifacts.py",
    "src/transport/DNS.QUIC.StreamModel.fst", "migration/DNS.Migration.PulseStream.fst",
    "src/concurrency/DNS.Worker.MinimalModel.fst",
    "src/concurrency/DNS.Worker.MinimalModel.Tests.fst",
    "src/concurrency/DNS.Worker.QuestionModel.fst",
    "src/concurrency/DNS.Worker.QuestionModel.Tests.fst",
    "src/concurrency/DNS.Worker.ReadyModel.fst", "src/concurrency/DNS.Worker.ReadyModel.Tests.fst",
    "src/concurrency/DNS.Worker.Minimal.fst", "src/transport/DNS.QUIC.Multiplexer.fst",
    "src/concurrency/DNS.ShellScheduler.fst", "src/concurrency/DNS.ShellScheduler.Tests.fst",
    "src/concurrency/DNS.ShellBoundary.fst", "src/transport/DNS.QUIC.TableModel.fst",
    "migration/DNS.Migration.PulseMultiplexer.fst", "migration/DNS.Migration.PulseMultiplexer.Tests.fst",
    "migration/DNS.Migration.PulseWorkerReady.fst", "migration/DNS.Migration.PulseWorkerReady.Tests.fst",
    "migration/DNS.Migration.PulseWorkerMinimal.fst",
    "migration/DNS.Migration.PulseWorkerMinimal.Tests.fst",
    "migration/DNS.Migration.PulseWorkerQuestion.fst",
    "migration/DNS.Migration.PulseWorkerQuestion.Tests.fst",
    "migration/c/ism_pulse_table.h", "migration/c/ism_pulse_stream.h",
    "migration/c/pulse_phase_decode.h", "migration/c/pulse_table_decode.h",
    "migration/c/pulse_worker_table.h", "migration/c/parser_worker.h", "migration/c/parser_worker.c",
    "migration/c/parser_worker_test.c", "migration/parser_runtime.mk", "migration/parser_stack.py",
    "migration/measure_parser_target.py",
    "migration/c/ism_pulse_worker.h", "migration/c/ism_pulse_worker.c",
    "migration/c/ism_pulse_worker_validator.h", "migration/c/ism_pulse_worker_everparse.c",
    "migration/c/pulse_response_ranges.h", "migration/c/pulse_worker_smoke.c",
    "migration/c/pulse_worker_cases.h", "migration/c/pulse_worker_everparse_smoke.c",
    "everparse/DNSProtocol.3d",
    "shell/ism_shell.c", "shell/ism_shell.h",
    "shell/pulse_worker_adapter.c", "shell/pulse_worker_adapter.h",
    "shell/pulse_table_adapter.c", "shell/pulse_table_adapter.h",
    "shell/pulse_stream_adapter.c", "shell/pulse_stream_adapter.h",
    "shell/pulse_response_adapter.c", "shell/pulse_response_adapter.h",
    "shell/pulse_send_adapter.c", "shell/pulse_send_adapter.h",
    "shell/msquic_adapter.c", "shell/ism_event_queue.c",
    "shell/msquic_adapter.h", "shell/ism_event_queue.h",
    "shell/msquic_runtime.c", "shell/msquic_runtime.h",
    "shell/msquic_connection_runtime.c", "shell/msquic_connection_runtime.h",
    "shell/link_shell_scaffold_smoke.c", "shell/link_msquic_adapter_smoke.c",
    "shell/link_msquic_runtime_smoke.c", "shell/link_event_queue_smoke.c",
    "shell/link_proof_audit_smoke.c", "shell/link_everparse_smoke.c",
    "shell/msquic_connection_smoke.c", "shell/msquic_stream_smoke.c",
    "migration/c/pulse_send_runtime_smoke.c",
    "migration/c/legacy_shell_oracle.c", "migration/c/pulse_worker_differential.c",
    "migration/c/pulse_worker_runtime_smoke.c", "migration/tests/test_checks.py",
)
PRODUCTS = ("DNS_Migration_PulseWorkerQuestion.c", "DNS_Migration_PulseWorkerQuestion.h",
            "DNS_Migration_PulseWorkerMinimal.c", "DNS_Migration_PulseWorkerMinimal.h",
            "DNS_Migration_PulseWorkerReady.c", "DNS_Migration_PulseWorkerReady.h",
            "DNS_Migration_PulseWorkerReady.o", "DNS_Migration_PulseWorkerMinimal.o",
            "DNS_Migration_PulseWorkerQuestion.o", "ism_pulse_worker.o", "libism_pulse_worker.a")
MANIFEST = "worker-manifest.json"
DISPATCH = "DNS_Migration_PulseWorkerReady_dispatch"
EXPORTS = {
    DISPATCH, "DNS_Migration_PulseWorkerReady_build_for_phase", "ism_pulse_worker_dispatch",
    "DNS_Migration_PulseWorkerQuestion_scan", "DNS_Migration_PulseWorkerQuestion_valid_id",
    "DNS_Migration_PulseWorkerQuestion_validate_request",
    "DNS_Migration_PulseWorkerQuestion_prepare_question_response",
    "DNS_Migration_PulseWorkerQuestion_prepare_validated_response",
    "ism_pulse_worker_abi_version", "ism_pulse_worker_prepare",
    "ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror",
    "DNS_Migration_PulseWorkerMinimal_prepare_response",
    "DNS_Migration_PulseWorkerMinimal_prepare_error_response",
    "DNS_Migration_PulseWorkerMinimal_prepare_empty_noerror_response",
}


def check_archive(directory):
    archive = directory / "libism_pulse_worker.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != sorted(name for name in PRODUCTS if name.endswith(".o")):
        raise ValueError("Unexpected Pulse worker archive members")
    symbols = shared.undefined_symbols(archive)
    if "ism_pulse_worker_validate_question" not in symbols:
        raise ValueError("Missing worker validator dependency")
    if DISPATCH not in symbols:
        raise ValueError("The worker adapter must call the extracted dispatcher.")
    allowed = {DISPATCH, "DNS_Migration_PulseWorkerQuestion_valid_id",
               "DNS_Migration_PulseWorkerQuestion_prepare_validated_response",
               "DNS_Migration_PulseWorkerMinimal_prepare_error_response",
               "DNS_Migration_PulseWorkerMinimal_prepare_empty_noerror_response",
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


def check_selection(shell, adapter, transport, queue, bridge):
    requirements = (
        (shell, {"ism_pulse_shell_worker_prepare", "ism_pulse_shell_worker_prepare_error",
                 "ism_pulse_shell_worker_prepare_empty_noerror"}),
        (adapter, {"ism_pulse_worker_dispatch", "ism_pulse_worker_abi_version", "ism_pulse_table_snapshot"}),
        (transport, {"ism_shell_dispatch_ready_stream_validated_minimal_response"}),
        (queue, {"ism_msquic_adapter_prepare_ready_response"}),
    )
    if any(not required <= symbols for symbols, required in requirements):
        raise ValueError("Pulse worker selection is incomplete.")
    if adapter & {"ism_pulse_table_find", "ism_pulse_table_apply", "ism_pulse_worker_prepare",
                  "ism_pulse_worker_prepare_error", "ism_pulse_worker_prepare_empty_noerror"}:
        raise ValueError("The worker adapter bypasses the dispatcher.")
    forbidden = {"DNS_ShellBoundary_shell_phase_code",
                 "DNS_ShellResponseBoundary_prepare_response_send_for_stream",
                 "DNS_ShellBoundary_process_ready_stream_for_response",
                 "DNS_ShellBoundary_process_ready_stream_for_empty_response",
                 "DNS_ShellBoundary_dispatch_ready_stream_for_response_via_scheduler",
                 "DNS_ShellBoundary_dispatch_ready_stream_for_empty_response_via_scheduler",
                 "DNS_ShellBoundary_process_ready_stream_for_validated_minimal_response",
                 "DNS_ShellBoundary_dispatch_ready_stream_for_validated_minimal_response_via_scheduler"}
    if forbidden & (shell | adapter | transport | queue):
        raise ValueError("Pulse worker selection includes a legacy worker path.")
    check_bridge(bridge)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("record", "check", "bridge", "selection"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--directory", type=Path)
    parser.add_argument("--object", type=Path)
    for name in ("adapter", "transport", "queue", "bridge"):
        parser.add_argument("--" + name, type=Path)
    parser.add_argument("--cc", default="cc")
    args = parser.parse_args()
    try:
        if args.mode == "selection":
            objects = [getattr(args, name) for name in ("object", "adapter", "transport", "queue", "bridge")]
            if any(path is None for path in objects):
                raise ValueError("The selection objects are required.")
            check_selection(*(shared.undefined_symbols(path) for path in objects))
            print("Pulse worker selection passed.")
        elif args.mode == "bridge":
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
