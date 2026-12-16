"""Compare the two parser executables and observe calls to the generated validators."""

import re
import subprocess
import sys
from pathlib import Path


def trace(header, directory):
    signatures = re.findall(r"^BOOLEAN (DnsprotocolCheck\w+)\(([^)]*)\);", header.read_text(), re.M)
    if not signatures:
        raise ValueError("Missing EverParse wrapper declarations")
    source = ['#include "DNSProtocolWrapper.h"', '#include <stdio.h>', '#include <stddef.h>',
              'extern uint8_t *parser_smoke_prefix;']
    flags = []
    for name, params in signatures:
        fields = [p.split()[-1].strip("*") for p in params.split(", ")]
        if fields[-2:] != ["base", "len"]:
            raise ValueError(f"Unexpected parameters for {name}")
        values = ", ".join(["(unsigned)" + f for f in fields[:-2]] +
                           ["base - parser_smoke_prefix", "(unsigned)len", "(unsigned)ok"])
        fmt = "%u," * (len(fields) - 2) + "%td,%u,%u"
        source.extend([f"BOOLEAN __real_{name}({params});", f"BOOLEAN __wrap_{name}({params})", "{",
                       f"  BOOLEAN ok = __real_{name}({', '.join(fields)});",
                       f'  printf("{name} {fmt}\\n", {values});', "  return ok;", "}"])
        flags.append("-Wl,--wrap=" + name)
    (directory / "calls.c").write_text("\n".join(source) + "\n")
    (directory / "link.rsp").write_text("\n".join(flags) + "\n")


def compare(directory, candidate="pulse"):
    tests = Path("src/protocol/DNS.Protocol.Parser.Tests.fst").read_text()
    fixtures = {}
    for name, body in re.findall(r"^let (\w+) : list FStar.UInt8.t =\s*\[([^\]]*)\]", tests, re.M):
        fixtures[name] = bytes(int(x.strip().removesuffix("uy"), 0)
                               for x in body.split(";") if x.strip())
    a = bytearray(fixtures["valid_single_answer_dns_response"])
    a[22:26] = bytes.fromhex("ff fe fd fc")
    fixtures["high_ttl"] = bytes(a)
    a[18:20] = bytes.fromhex("ff fe")
    fixtures["unknown_answer"] = bytes(a)
    opt = bytearray(fixtures["valid_edns0_opt_dns_query"])
    opt[4:6] = b"\0\0"
    del opt[12:17]
    fixtures["opt_without_question"] = bytes(opt)
    fixtures["empty"] = b""

    wrappers = set()
    for name, packet in fixtures.items():
        def run(exe):
            return subprocess.run([directory / exe], input=packet, stdout=subprocess.PIPE,
                                  check=True).stdout.decode().splitlines()
        stable, pulse = run("stable"), run(candidate)
        if stable != pulse:
            raise ValueError(f"{name}: stable {stable!r}, Pulse {pulse!r}")
        if len(pulse) == 2:
            wrapper, args = pulse[0].split()
            if args.endswith(",1") and pulse[1].startswith("packet "):
                wrappers.add(wrapper)
        if name == "nonzero_answer_count_dns_query" and not (
                len(pulse) == 2 and pulse[0].endswith(",1") and pulse[1] == "none"):
            raise ValueError("Expected parser rejection after validator acceptance")
        if name == "empty" and pulse != ["none"]:
            raise ValueError("Unexpected empty input result")
        if name == "nonroot_edns0_opt_dns_query" and not (
                len(pulse) == 2 and pulse[0].endswith(",0") and pulse[1] == "none"):
            raise ValueError("Expected validator rejection")
        if name == "high_ttl" and str(0xfffefdfc) not in pulse[-1]:
            raise ValueError("Incorrect unsigned TTL")
    declared = set(re.findall(r"return (DnsprotocolCheck\w+)\(",
                              Path("migration/c/parser_everparse.c").read_text()))
    if len(declared) != 19 or wrappers != declared:
        raise ValueError(f"Missing successful validator cases: {sorted(declared - wrappers)}")
    print(f"Both parsers agree on {len(fixtures)} fixtures and all {len(wrappers)} validator calls.")


if __name__ == "__main__":
    if sys.argv[1] == "trace":
        trace(Path(sys.argv[2]), Path(sys.argv[3]))
    elif sys.argv[1] == "compare":
        compare(Path(sys.argv[2]), *sys.argv[3:])
    else:
        raise SystemExit("Expected trace or compare")
