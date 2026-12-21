"""Check the Pulse send archive and runtime selection."""

import argparse
from pathlib import Path
import subprocess
import sys

import check_stream_artifacts as shared

SOURCES = (
    *shared.SHELL_TYPE_SOURCES,
    "Makefile", "migration/candidate.mk", "migration/toolchain.lock",
    "migration/check_toolchain.py", "migration/check_stream_artifacts.py",
    "migration/check_send_artifacts.py",
    "src/transport/DNS.QUIC.StreamModel.fst", "src/transport/DNS.QUIC.TableModel.fst",
    "src/transport/DNS.QUIC.ResponseModel.fst",
    "migration/DNS.Migration.PulseStream.fst",
    "migration/DNS.Migration.PulseMultiplexer.fst",
    "migration/DNS.Migration.PulseMultiplexer.Tests.fst",
    "migration/DNS.Migration.PulseResponse.fst",
    "migration/DNS.Migration.PulseIngress.fst",
    "migration/DNS.Migration.PulseSend.fsti", "migration/DNS.Migration.PulseSend.fst",
    "migration/DNS.Migration.PulseSend.Tests.fst",
    "migration/DNS.Migration.PulseSend.Reservation.Tests.fst",
    "migration/DNS.Migration.PulseSend.Identity.Tests.fst",
    "migration/DNS.Migration.PulseSend.Ingress.Tests.fst",
    "migration/DNS.Migration.PulseSend.Close.Tests.fst",
    "migration/c/ism_pulse_stream.h", "migration/c/ism_pulse_table.h",
    "migration/c/pulse_phase_decode.h", "migration/c/pulse_phase_encode.h",
    "migration/c/pulse_response_ranges.h", "migration/c/ism_pulse_ingress.h",
    "migration/c/ism_pulse_send.h", "migration/c/ism_pulse_send.c",
    "migration/c/pulse_send_smoke.c", "migration/c/pulse_send_abi_smoke.c",
    "migration/c/pulse_send_ingress_smoke.c",
    "migration/c/pulse_guarded_ingress_runtime_smoke.c", "migration/ingress.mk",
    "migration/c/pulse_ingress_runtime_smoke.c",
    "migration/c/pulse_send_runtime_smoke.c", "migration/tests/test_checks.py",
    "shell/pulse_send_adapter.h", "shell/pulse_send_adapter.c",
    "shell/pulse_stream_adapter.h", "shell/pulse_stream_adapter.c",
    "shell/ism_shell.h", "shell/ism_shell.c", "shell/pulse_table_adapter.h", "shell/pulse_table_adapter.c",
    "shell/msquic_adapter.h", "shell/msquic_adapter.c",
    "shell/ism_event_queue.h", "shell/ism_event_queue.c",
    "shell/msquic_runtime.h", "shell/msquic_runtime.c",
    "shell/msquic_connection_runtime.h", "shell/msquic_connection_runtime.c",
    "shell/link_msquic_adapter_smoke.c", "shell/link_event_queue_smoke.c",
    "shell/link_msquic_runtime_smoke.c", "shell/msquic_connection_smoke.c", "shell/msquic_stream_smoke.c",
)
PRODUCTS = ("DNS_Migration_PulseSend.c", "DNS_Migration_PulseSend.h",
            "DNS_Migration_PulseSend.o", "ism_pulse_send.o", "libism_pulse_send.a")
MANIFEST = "send-manifest.json"
GUARDED_INGRESS_EXPORTS = {"DNS_Migration_PulseSend_ingress_while_pending", "ism_pulse_send_ingress",
                         "ism_pulse_send_check_input"}


def check_archive(directory):
    archive = directory / "libism_pulse_send.a"
    members = subprocess.check_output(["ar", "t", str(archive)], text=True).splitlines()
    if sorted(members) != ["DNS_Migration_PulseSend.o", "ism_pulse_send.o"]:
        raise ValueError("Unexpected Pulse send archive members")
    allowed = {"DNS_Migration_PulseSend_" + name for name in (
        "create_slot", "destroy_slot", "reject_idle_notification", "begin_send",
        "inspect_pending", "find_while_pending", "allocate_while_pending", "close_other", "finish_send",
        "ingress_while_pending")}
    # Box allocation/free lower to the standard allocator; calloc may replace
    # malloc + initialization. printf/exit are generated unreachable-tag aborts.
    allowed |= {"malloc", "calloc", "free", "printf", "exit",
                "memcpy", "memmove", "memset", "__stack_chk_fail"}
    unexpected = shared.undefined_symbols(archive) - allowed
    if unexpected:
        raise ValueError("Unexpected Pulse send runtime dependencies: " + str(sorted(unexpected)))
    exports = subprocess.check_output(["nm", "-g", "--defined-only", str(archive)], text=True)
    names = {line.split()[-1] for line in exports.splitlines() if len(line.split()) >= 2}
    if any(name.startswith("DNS_Migration_PulseIngress_") or
           name in {"handle_authenticated_stream_fragment", "fragment_result",
                    "ingress_target", "guarded_ingress_result",
                    "DNS_Migration_PulseSend_ingress_target",
                    "DNS_Migration_PulseSend_guarded_ingress_result"} for name in names):
        raise ValueError("The send archive must exclude ingress helpers.")
    if not GUARDED_INGRESS_EXPORTS <= names:
        raise ValueError("The send archive lacks guarded ingress exports.")


def options():
    return dict(sources=SOURCES, products=PRODUCTS, manifest=MANIFEST, archive_check=check_archive)


def check_selection(shell, adapter, transport, runtime, queue, guarded=False):
    if not guarded and GUARDED_INGRESS_EXPORTS & (shell | adapter | transport | runtime | queue):
        raise ValueError("Runtime selection must exclude guarded ingress until integration review.")
    if guarded:
        if not {"ism_pulse_shell_send_ingress"} <= shell or \
                not {"ism_pulse_send_ingress", "ism_pulse_send_check_input", "ism_pulse_ingress_abi_version",
                     "ism_pulse_ingress_phase_code", "ism_pulse_ingress_reject_empty_fin"} <= adapter or \
                "ism_pulse_shell_send_check_input" not in runtime:
            raise ValueError("Guarded ingress selection is incomplete.")
        if "DNS_Migration_PulseSend_ingress_while_pending" in shell | adapter | transport | runtime | queue:
            raise ValueError("Guarded ingress selection includes a generated entry point.")
    requirements = (
        (shell, {"ism_pulse_shell_send_find", "ism_pulse_shell_send_open",
                 "ism_pulse_shell_send_close", "ism_pulse_shell_send_locked"}),
        (adapter, {"ism_pulse_send_create", "ism_pulse_send_load_table", "ism_pulse_send_begin",
                   "ism_pulse_send_finish", "ism_pulse_send_table_apply", "ism_pulse_send_destroy"}),
        (transport, {"ism_pulse_shell_send_begin", "ism_pulse_shell_send_finish"}),
        (runtime, {"ism_msquic_adapter_capture_send", "ism_shell_event_queue_enqueue_send_notification",
                   "ism_msquic_adapter_on_send_notification"}),
        (queue, {"ism_msquic_adapter_on_send_notification"}),
    )
    for symbols, required in requirements:
        if not required <= symbols:
            raise ValueError("Pulse send selection is incomplete")
    forbidden = {"ism_shell_dispatch_response_send_finished", "ism_msquic_adapter_on_send_complete",
                 "ism_shell_event_queue_enqueue_send_complete",
                 "DNS_ShellBoundary_dispatch_response_send_finished_via_scheduler",
                 "DNS_ShellResponseBoundary_complete_response_send_for_stream"}
    if forbidden & (adapter | transport | runtime | queue):
        raise ValueError("Pulse send selection includes legacy completion")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("record", "check", "selection"))
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--directory", type=Path)
    for name in ("object", "adapter", "transport", "runtime", "queue"):
        parser.add_argument("--" + name, type=Path)
    parser.add_argument("--cc", default="cc")
    parser.add_argument("--guarded-ingress", action="store_true")
    args = parser.parse_args()
    try:
        if args.mode == "selection":
            objects = [getattr(args, name) for name in ("object", "adapter", "transport", "runtime", "queue")]
            if any(path is None for path in objects):
                raise ValueError("All five selection objects are required")
            check_selection(*(shared.undefined_symbols(path) for path in objects), guarded=args.guarded_ingress)
            print("Pulse send selection passed")
            return 0
        if args.directory is None:
            raise ValueError("--directory is required")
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
