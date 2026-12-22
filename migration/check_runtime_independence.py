"""Check the independent worker runtime build."""

import argparse
from pathlib import Path
import subprocess
import sys

FORBIDDEN = ("DNS_Shell", "DNS_QUIC_", "DNS_Protocol", "DNS_Security_",
             "EverCrypt_", "Steel_", "Spec_Agile_", "legacy_ism_", "native_ism_")
REQUIRED = {"ism_shell_connection_init", "ism_pulse_shell_worker_prepare",
            "ism_pulse_response_prepare", "ism_pulse_send_begin",
            "ism_pulse_stream_data", "ism_pulse_table_apply",
            "DNS_Migration_PulseMultiplexer_dispatch_close",
            "ism_pulse_worker_dispatch", "DNS_Migration_PulseWorkerReady_dispatch",
            "ism_pulse_worker_validate_question", "DnsprotocolCheckDnsUncompressedQuestion"}


def check_dependencies(text):
    if ":" not in text or not any(token.endswith(".c") for token in text.split()):
        raise ValueError("The dependency file is incomplete.")
    for token in text.replace("\\\n", " ").split():
        name = Path(token).name
        if name.startswith(FORBIDDEN) or name == "link_krml_compat_stubs.c":
            raise ValueError("A legacy dependency entered the runtime build.")


def check_symbols(symbols, ingress=False, guarded=False):
    if any(name.startswith(FORBIDDEN) for name in symbols):
        raise ValueError("A legacy dependency entered the runtime build.")
    required = REQUIRED.copy()
    if ingress or guarded:
        required = (REQUIRED - {"ism_pulse_stream_data"}) | {
            "ism_pulse_ingress_fragment", "DNS_Migration_PulseIngress_handle_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_dispatch_authenticated_stream_fragment",
            "DNS_Migration_PulseIngress_reject_empty_fin", "ism_pulse_ingress_reject_empty_fin"}
        if {"ism_pulse_stream_data", "ism_pulse_stream_fin"} & symbols or \
                any(name.startswith(("DNS_Migration_PulseStream_handle_", "DNS_Migration_PulseStream_dispatch_"))
                    for name in symbols):
            raise ValueError("The combined runtime includes a separate stream implementation.")
    else:
        required |= {"DNS_Migration_PulseStream_dispatch_authenticated_stream_data",
                     "DNS_Migration_PulseStream_dispatch_authenticated_stream_fin"}
    if guarded:
        required |= {"ism_pulse_shell_send_ingress", "ism_pulse_shell_send_check_input",
                     "ism_pulse_send_ingress", "ism_pulse_send_check_input",
                     "ism_pulse_ingress_phase_code", "DNS_Migration_PulseIngress_shell_phase_code",
                     "DNS_Migration_PulseSend_ingress_while_pending"}
    if not required <= symbols:
        raise ValueError("A required runtime symbol is missing.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dependencies", type=Path, nargs="+", required=True)
    parser.add_argument("--binary", type=Path, nargs="+", required=True)
    parser.add_argument("--ingress", action="store_true")
    parser.add_argument("--guarded-ingress", action="store_true")
    args = parser.parse_args()
    try:
        for path in args.dependencies:
            check_dependencies(path.read_text())
        for path in args.binary:
            output = subprocess.check_output(["nm", "-a", str(path)], text=True)
            symbols = {line.split()[-1] for line in output.splitlines() if len(line.split()) >= 2}
            check_symbols(symbols, args.ingress, args.guarded_ingress)
        print("Runtime dependency checks passed.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
