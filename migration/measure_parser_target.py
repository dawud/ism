"""Measure the stack in a trusted, finite parser test on the current host."""

import argparse
import hashlib
import json
from pathlib import Path
import platform
import re
import subprocess

import parser_stack as stack


def samples(output):
    readings = []
    for line in output.splitlines():
        match = re.fullmatch(r"The Pulse parser accepted ([0-9]+) bytes with ([0-9]+) bytes of stack available\.", line)
        if not match:
            raise ValueError("The server must print only stack samples on standard output.")
        length, available = map(int, match.groups())
        if not 12 <= length <= 65535 or available < stack.STACK_LIMIT:
            raise ValueError("The parser reported an invalid input length or insufficient stack.")
        readings.append({"input_bytes": length, "available_after_reserve": available})
    if not readings:
        raise ValueError("The server did not report a successful parse.")
    return readings


def measure(binary, reports, target, callback, arguments, runs, timeout):
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise ValueError("The measurement requires x86-64 Linux.")
    if not target.strip():
        raise ValueError("Use a nonempty target name.")
    if runs < 1 or timeout < 1:
        raise ValueError("Use positive values for the run count and timeout.")
    if not binary.is_file():
        raise ValueError("The server binary must be a regular file.")
    with binary.open("rb") as stream:
        header = stream.read(20)
    if header[:6] != b"\x7fELF\x02\x01" or header[18:] != b"\x3e\x00":
        raise ValueError("Use an executable for x86-64 Linux.")
    if not reports or len({p.resolve() for p in [binary, *reports]}) != len(reports) + 1:
        raise ValueError("Pass the GCC reports for this executable.")

    def fingerprints():
        return {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in [binary, *reports]}

    def check_inputs():
        if hashes != fingerprints():
            raise ValueError("The server or its stack reports changed during the measurement.")

    hashes = fingerprints()
    bounds = stack.stack_bounds(reports, binary, server=True, callback_name=callback)
    check_inputs()
    observations = []
    for _ in range(runs):
        output = subprocess.check_output([binary.resolve(), *arguments], text=True, timeout=timeout)
        check_inputs()
        readings = samples(output)
        if callback == stack.LOOPBACK and (len(readings) != 1 or readings[0]["input_bytes"] != 33):
            raise ValueError("The loopback test must report one successful parse of 33 bytes.")
        observations.append(readings)
    minimum = min(s["available_after_reserve"] for run in observations for s in run)
    return {
        "target": target,
        "loopback": callback == stack.LOOPBACK,
        "callback": callback,
        "platform": platform.platform(),
        "binary": str(binary),
        "binary_bytes": binary.stat().st_size,
        "sha256": hashes,
        "glibc_build_id": stack.LIBC_BUILD_ID,
        "msquic_build_id": stack.MSQUIC_BUILD_ID,
        "bounds_bytes": {name: size for name, (size, _) in bounds.items()},
        "parser_budget_bytes": stack.STACK_LIMIT,
        "platform_reserve_bytes": stack.STACK_RESERVE,
        "minimum_available_after_reserve": minimum,
        "runs": observations,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--callback", default=stack.LOOPBACK)
    parser.add_argument("--arg", action="append", default=[],
                        help="Pass one argument to the server test. Repeat this option for each argument.")
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("reports", type=Path, nargs="+")
    args = parser.parse_args()
    try:
        result = measure(args.binary, args.reports, args.target, args.callback, args.arg, args.runs, args.timeout)
    except subprocess.SubprocessError:
        parser.error("The server test failed or exceeded its time limit.")
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(result, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
