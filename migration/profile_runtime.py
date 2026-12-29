"""Sample the two M5 workloads with Linux perf and resolve inlined range checks."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import statistics
import subprocess
import tempfile

from check_runtime_independence import check_symbols


GROUPS = ("phase_to_wire", "table_snapshot", "table_decode", "table_ranges",
          "other_ranges", "other", "external")
DEBUG_SYMBOLS = {"ism_shell_on_authenticated_stream_fragment", "ism_pulse_ingress_combined",
                 "ism_pulse_ingress_fragment", "ism_pulse_table_snapshot", "ism_pulse_table_apply",
                 "ism_pulse_shell_worker_prepare", "ism_pulse_worker_dispatch"}


def output(*args, stdin=None):
    return subprocess.check_output(args, text=True, input=stdin)


def check_binary(binary):
    # The profiler uses absolute instruction addresses from a fixed executable.
    with binary.open("rb") as stream:
        header = stream.read(18)
    if header[:6] != b"\x7fELF\x02\x01" or header[16:] != b"\x02\x00":
        raise ValueError("Use a fixed-address 64-bit Linux executable.")
    symbols = output("nm", "-a", binary)
    check_symbols({line.split()[-1] for line in symbols.splitlines() if line.strip()}, guarded=True)
    addresses = {int(fields[0], 16) for line in symbols.splitlines()
                 if len(fields := line.split()) == 3 and fields[2] in DEBUG_SYMBOLS}
    if len(addresses) != len(DEBUG_SYMBOLS):
        raise ValueError("The binary lacks a required adapter.")
    frames = resolve(binary, addresses)
    if any(stack[-1][1] == "??" for stack in frames.values()):
        raise ValueError("Rebuild the shell and archives with CC='cc -g'.")


def resolve(binary, addresses):
    text = output("addr2line", "-afis", "-e", binary,
                  stdin="".join(f"{ip:x}\n" for ip in addresses))
    lines = iter(text.splitlines())
    stacks = {}
    stack = None
    for line in lines:
        if line.startswith("0x"):
            stack = stacks[int(line, 16)] = []
        else:
            location = next(lines, None)
            if stack is None or location is None:
                raise ValueError("Malformed addr2line output.")
            stack.append((line, location.split(":")[0]))
    if stacks.keys() != addresses or not all(stacks.values()):
        raise ValueError("Incomplete addr2line output.")
    return stacks


def category(stack):
    # Keep each sample in one group, including nested inlined range checks.
    names = {name for name, _ in stack}
    table = "ism_pulse_decode_table" in names
    if any(file == "pulse_response_ranges.h" or
           (file == "ism_pulse_ingress.c" and name in {"range_ok", "disjoint"})
           for name, file in stack):
        return "table_ranges" if table else "other_ranges"
    if table:
        return "table_decode"
    if "ism_pulse_phase_to_wire" in names:
        return "phase_to_wire"
    if "ism_pulse_table_snapshot" in names:
        return "table_snapshot"
    return "other"


def summarize(binary, samples):
    addresses = Counter()
    groups = Counter(dict.fromkeys(GROUPS, 0))
    for line in samples.splitlines():
        if not line.strip():
            continue
        ip, image = line.split(maxsplit=1)
        if image == f"({binary})":
            addresses[int(ip, 16)] += 1
        else:
            groups["external"] += 1
    if not addresses:
        raise ValueError("No samples from the measurement binary.")
    stacks = resolve(binary, addresses.keys())
    for ip, count in addresses.items():
        groups[category(stacks[ip])] += count
    total = sum(groups.values())
    return {"samples": total, "counts": dict(groups),
            "percent": {name: round(100 * n / total, 2) for name, n in groups.items()}}


def profile(binary, workload, data):
    run = output("perf", "record", "-q", "-e", "cpu-clock:u", "-F", "3997",
                 "-o", data, "--", binary, workload)
    times = re.findall(r"^" + workload + r" ([0-9]+\.[0-9]) ns/op$", run, re.MULTILINE)
    if len(times) != 9 or run.count(" ns/op") != 9:
        raise ValueError(f"Expected nine measurements for {workload} alone.")
    samples = output("perf", "script", "-i", data, "-F", "ip,dso")
    result = summarize(binary, samples)
    result["median_ns_per_op"] = statistics.median(map(float, times))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    binary = args.binary.resolve()
    try:
        check_binary(binary)
        digest = hashlib.sha256(binary.read_bytes()).hexdigest()
        with tempfile.TemporaryDirectory(prefix="ism-perf-") as directory:
            results = {case: profile(binary, case, Path(directory) / case)
                       for case in ("header", "question")}
        if digest != hashlib.sha256(binary.read_bytes()).hexdigest():
            raise ValueError("The measurement binary changed during profiling.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    print(json.dumps({"binary": str(binary), "sha256": digest, **results}, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
