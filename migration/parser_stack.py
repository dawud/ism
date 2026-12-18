"""Calculate bounds for project frames in the standalone parser."""

import argparse
import re
from collections import defaultdict
from functools import cache
from pathlib import Path


ENTRY = "ism_parser_parse"
PULSE = "DNS_Migration_PulseParser_parse_dns_packet_buffer"
QUESTIONS = "DNS_Protocol_ParserModel_parse_questions_bytes"
RECORDS = "DNS_Protocol_ParserModel_parse_resource_records_bytes_at"
STACK_LIMIT = 65536
RED_ZONE = 128
LIBC = {"_setjmp", "longjmp", "__assert_fail", "exit", "fprintf", "printf"}
ERROR_CALLBACKS = {"DefaultErrorHandler", "DNSProtocolEverParseError"}


@cache
def source_lines(path):
    return Path(path).read_text().splitlines()


def callback(unit, caller, location):
    path, line, _ = location.rsplit(":", 2)
    expression = source_lines(path)[int(line) - 1].strip()
    if (unit == "workspace-parser" and caller == PULSE
            and expression == "bool ok = check(buf, len, kind, bytes);"):
        return "ism_parser_validate"
    if unit == "DNSProtocol" and expression.startswith("ErrorHandlerFn("):
        return str(Path(path).with_name("DNSProtocolWrapper.c")) + ":DefaultErrorHandler"
    raise ValueError(f"Unknown indirect call at {location}")


def read_graph(reports):
    frames = {}
    edges = defaultdict(set)
    for report in reports:
        for line in report.read_text().splitlines():
            if line.startswith("node:") and " bytes (" in line:
                node = re.search(r'title: "([^"]+)"', line)[1]
                size, kind = re.search(r'(\d+) bytes \(([^)]+)\)', line).groups()
                if kind not in {"static", "dynamic,bounded"} or node in frames:
                    raise ValueError(f"Ambiguous frame for {node}")
                frames[node] = int(size)
            if line.startswith("edge:"):
                caller, callee = re.findall(r'(?:sourcename|targetname): "([^"]+)"', line)
                if callee == "__indirect_call":
                    location = re.search(r'label: "([^"]+)"', line)[1]
                    callee = callback(report.stem, caller, location)
                edges[caller].add(callee)
    return frames, edges


def assess(frames, edges, questions, records, selected):
    # The source review in docs/PULSE_PARSER_RESOURCES.md establishes these depth limits.
    depths = {
        "DNS_Name_dns_name_length": 128,
        "DNS_Name_parse_qname_bounded": 129,
        "DNS_Name_parse_qname_compressed_bounded": 129,
        "DNS_Name_scan_wire_name": 129,
        "DNS_Name_scan_wire_questions": questions,
        "DNS_Name_scan_wire_records": records,
        QUESTIONS: questions,
        RECORDS: records,
        "FStar_List_Tot_Base_append__krml_checked_int_t": 257,
    }
    active = set()
    recursive = set()

    @cache
    def visit(node):
        if node in LIBC:
            return {node: 0}
        if node in active or node not in frames:
            raise ValueError(f"Unknown cycle or frame at {node}")
        active.add(node)
        name = node.rsplit(":", 1)[-1]
        callees = edges[node] - {node}
        size = frames[node]
        if node in edges[node]:
            if name not in depths:
                raise ValueError(f"Unknown recursion depth for {node}")
            recursive.add(name)
            size *= depths[name]
        if node == PULSE and not selected:
            required = {QUESTIONS, RECORDS, "ism_parser_validate"}
            if not required <= callees:
                raise ValueError("Review the subset dispatch in the generated parser")
            callees -= required
        bounds = {"project": size}
        if name in ERROR_CALLBACKS:
            bounds[name] = size
        for callee in callees:
            for endpoint, amount in visit(callee).items():
                bounds[endpoint] = max(bounds.get(endpoint, 0), size + amount)
        active.remove(node)
        return bounds

    result = visit(ENTRY)
    if selected and recursive != depths.keys():
        raise ValueError(f"Review the recursive functions: {recursive ^ depths.keys()}")
    if selected and not ERROR_CALLBACKS <= result.keys():
        raise ValueError("Missing callback")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path, nargs="+")
    frames, edges = read_graph(parser.parse_args().reports)
    wrappers = {name for name in edges["ism_parser_validate"] if name.startswith("DnsprotocolCheck")}
    if len(wrappers) != 19:
        raise ValueError("Expected 19 validator wrappers")
    # The question wrapper skips the header. Each question needs five bytes and each record needs eleven.
    body = 271 - 12
    cases = (
        ("No subset", 2, 2, False),
        ("Uncompressed question", 1 + body // 5, 1 + body // 11, True),
        ("One answer", 2, 2, True),
        ("Two A answers", 2, 3, True),
        ("OPT without question", 1, 2, True),
        ("OPT with question", 2, 2, True),
    )
    print("Project frames exclude external library code.")
    for label, questions, records, selected in cases:
        bounds = assess(frames, edges, questions, records, selected)
        largest = bounds.pop("project") + RED_ZONE
        print(f"{label} | project <= {largest} bytes | available >= {STACK_LIMIT - largest} bytes")
        for endpoint, size in sorted(bounds.items()):
            print(f"  {endpoint} <= {size} bytes")
        if largest > STACK_LIMIT:
            raise SystemExit("Project frame bound exceeds 64 KiB")


if __name__ == "__main__":
    main()
