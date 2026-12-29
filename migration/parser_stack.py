"""Check the parser stack against GCC reports and the linked release binary."""

import argparse
import os
import re
import subprocess
from collections import Counter, defaultdict
from functools import cache
from pathlib import Path

from check_runtime_independence import check_symbols


ENTRY = "ism_parser_parse"
PULSE = "DNS_Migration_PulseParser_parse_dns_packet_buffer"
QUESTIONS = "DNS_Protocol_ParserModel_parse_questions_bytes"
RECORDS = "DNS_Protocol_ParserModel_parse_resource_records_bytes_at"
PAYLOAD_SCANS = {"DNS_Protocol_OPT_valid_options_prefix", "DNS_Protocol_ParserModel_valid_txt_prefix"}
PAYLOAD_COPY = "DNS_Protocol_Payload_bytes_of_prefix"
STACK_LIMIT = 65536
STACK_RESERVE = 16384
WORKER = "ism_parser_worker_parse"
LOOPBACK = "ism_msquic_stream_smoke_server_stream_callback"
RUNTIME = "ism_msquic_runtime_stream_callback"
MSQUIC_BUILD_ID = "af8aa2a43f3a538d9811dc87ba22762210653213"
RED_ZONE = 128
# The library costs include the return address. See docs/PULSE_PARSER_RESOURCES.md.
LIBC_BUILD_ID = "79bea8ccf296ed42137a854a0cb75020bb783545"
RECOVERY = {"_setjmp": 8, "longjmp": 80}
DIAGNOSTICS = {"__assert_fail", "exit", "fprintf", "printf"}
LIBC = RECOVERY.keys() | DIAGNOSTICS
ERROR_CALLBACKS = {"DefaultErrorHandler", "DNSProtocolEverParseError"}
SWITCHES = {
    "ism_parser_validate", "u16_to_qtype", "generated_uncompressed_question_answer_packet_fields",
    RECORDS, PULSE, "DNS_Migration_ParserCall_for_subset",
}


@cache
def source_lines(path):
    return Path(path).read_text().splitlines()


def expression_at(location):
    path, line, _ = location.rsplit(":", 2)
    return source_lines(path)[int(line) - 1].strip()


def callback(unit, caller, location):
    expression = expression_at(location)
    if (unit == "workspace-parser" and caller == PULSE
            and expression == "bool ok = check(buf, len, kind, bytes);"):
        return "ism_parser_validate"
    if unit == "DNSProtocol" and expression.startswith("ErrorHandlerFn("):
        path = location.rsplit(":", 2)[0]
        return str(Path(path).with_name("DNSProtocolWrapper.c")) + ":DefaultErrorHandler"
    raise ValueError(f"Unknown indirect call at {location}")


def check_library_call(unit, callee, location):
    expression = expression_at(location)
    if unit == "parser_workspace":
        if (callee, expression) in {("_setjmp", "if (setjmp(scope.exhausted)) {"),
                                    ("longjmp", "longjmp(active->exhausted, 1);")}:
            return
    if unit == "parser_support":
        if callee == "__assert_fail" and expression in {
            "assert(data && data->tag == Prims_Cons);", "assert(data && data->tag == Prims_Nil);",
            "assert(a >= 0 && b > 0);", "assert(n >= 0 && n <= UINT8_MAX);",
        }:
            return
        if callee in {"printf", "exit"} and expression == "RETURN_OR((int64_t)a * b);":
            return
    if unit == "workspace-parser" and callee in {"printf", "fprintf", "exit"}:
        if expression.startswith(("KRML_HOST_EPRINTF(\"KaRaMeL incomplete match ", "KRML_HOST_EXIT(253U);",
                                  "KRML_HOST_EXIT(255U);")):
            return
        if expression.startswith(("KRML_HOST_EPRINTF(\"KaRaMeL abort ", "KRML_EABORT(", "return KRML_EABORT(")):
            path, line, _ = location.rsplit(":", 2)
            message = " ".join(source_lines(path)[int(line) - 1:int(line) + 3]).split(";", 1)[0]
            if ('"unreachable (pattern matches are exhaustive in F*)"' in message
                    or '"unreachable, returns inserted above"' in message):
                return
    raise ValueError(f"Unexpected library call to {callee} at {location}")


def read_graph(reports, binary=None, server=False, callback_name=LOOPBACK):
    frames = {}
    edges = defaultdict(set)
    aliases = set()
    indirect = Counter()
    for report in reports:
        if report.stem == "parser_workspace_test":
            continue
        for line in report.read_text().splitlines():
            if line.startswith("node:") and "shape : triangle" in line:
                aliases.add(re.search(r'title: "([^"]+)"', line)[1])
            if line.startswith("node:") and " bytes (" in line:
                node = re.search(r'title: "([^"]+)"', line)[1]
                if binary and node == "DNSProtocolEverParseError" and report.stem != "everparse_error":
                    raise ValueError("The parser requires the shell error hook")
                size, kind = re.search(r'(\d+) bytes \(([^)]+)\)', line).groups()
                if kind not in {"static", "dynamic,bounded"} or node in frames:
                    raise ValueError(f"Ambiguous frame for {node}")
                frames[node] = int(size)
            if line.startswith("edge:"):
                caller, callee = re.findall(r'(?:sourcename|targetname): "([^"]+)"', line)
                location = re.search(r'label: "([^"]+)"', line)
                if callee == "__indirect_call":
                    indirect[caller] += 1
                    callee = callback(report.stem, caller, location[1])
                elif binary and callee in LIBC:
                    check_library_call(report.stem, callee, location[1])
                elif binary and caller == ENTRY and callee == PULSE:
                    if not expression_at(location[1]).startswith(PULSE + "(NULL, ism_parser_validate,"):
                        raise ValueError("Review the parser validator callback")
                elif binary and report.stem == "DNSProtocolWrapper" and callee.startswith("DnsprotocolValidate"):
                    if "&DefaultErrorHandler," not in expression_at(location[1]):
                        raise ValueError("Review the validator error callback")
                edges[caller].add(callee)
    if binary:
        check_binary(binary, frames, edges, aliases, indirect, server, callback_name)
    return frames, edges


def check_library(binary, server=False):
    if any(os.getenv(key) for key in ("LD_PRELOAD", "LD_AUDIT", "LD_PROFILE")):
        raise ValueError("The release check requires the standard library bindings")
    dynamic = subprocess.check_output(["readelf", "-d", binary], text=True)
    if "BIND_NOW" not in dynamic:
        raise ValueError("The release binary must use eager binding")
    needed = ["libmsquic.so.2", "libc.so.6"] if server else ["libc.so.6"]
    if re.findall(r"\(NEEDED\).*?\[(.*?)\]", dynamic) != needed:
        raise ValueError("Review the release target and its library bindings")
    imports = subprocess.check_output(["nm", "-D", "--undefined-only", binary], text=True)
    if not all(f" U {name}@GLIBC_2.2.5\n" in imports for name in RECOVERY):
        raise ValueError("Review the library bindings for recovery")
    if server and not all(f" U {name}@msquic\n" in imports for name in ("MsQuicOpenVersion", "MsQuicClose")):
        raise ValueError("The server requires the reviewed MsQuic entry points.")
    libraries = subprocess.check_output(["ldd", binary], text=True)
    if server:
        msquic = re.search(r"libmsquic\.so\.2 => (/\S+)", libraries)
        if not msquic or msquic[1] != "/opt/msquic/lib/libmsquic.so.2":
            raise ValueError("Review the MsQuic library path.")
        notes = subprocess.check_output(["readelf", "-n", msquic[1]], text=True)
        if f"Build ID: {MSQUIC_BUILD_ID}\n" not in notes:
            raise ValueError("The MsQuic library changed. Review the callback stack.")
    libc = re.search(r"libc\.so\.6 => (/\S+)", libraries)
    if not libc:
        raise ValueError("The release binary requires the reviewed C library")
    notes = subprocess.check_output(["readelf", "-n", libc[1]], text=True)
    if f"Build ID: {LIBC_BUILD_ID}\n" not in notes:
        raise ValueError("The library changed. Review its stack use.")


def resolve_aliases(binary, frames, edges, aliases):
    symbols = subprocess.check_output(["nm", "--defined-only", binary], text=True)
    addresses = defaultdict(list)
    for address, name in re.findall(r"^(\w+) [tT] (\S+)$", symbols, re.M):
        addresses[name].append(address)
    # GCC marks aliases with a triangle. Check the shared address before following the edge.
    for alias in aliases:
        target, = edges[alias]
        name = alias.rsplit(":", 1)[-1]
        if (target not in frames or alias in frames or len(addresses[name]) != 1
                or addresses[name] != addresses[target.rsplit(":", 1)[-1]]):
            raise ValueError(f"Unknown compiler alias {alias}")
        frames[alias] = 0


def reachable_functions(edges, aliases, entry=ENTRY):
    pending = [entry]
    reachable = {}
    while pending:
        node = pending.pop()
        if node in LIBC or node in aliases:
            continue
        name = node.rsplit(":", 1)[-1]
        if name in reachable:
            if reachable[name] != node:
                raise ValueError(f"Ambiguous symbol {name}")
            continue
        reachable[name] = node
        for child in edges[node]:
            if child in aliases:
                pending.extend(edges[child])
            else:
                pending.append(child)
    return reachable


def check_wire_scan(edges):
    # The wire scan must skip bytes without a temporary list.
    names = reachable_functions(edges, set(), "DNS_Name_scan_wire_questions")
    helpers = {name.split(".")[0] for name in names}
    copies = {"split_bytes", "DNS_Name_split_bytes", "DNS_Name_split_bytes_from",
              "FStar_List_Tot_Base_rev_acc__uint8_t"}
    if "DNS_Name_skip_bytes" not in helpers or copies & helpers:
        raise ValueError("Review the wire scan for temporary byte lists")


def check_payload_scans(edges):
    if not PAYLOAD_SCANS | {PAYLOAD_COPY} <= edges[RECORDS]:
        raise ValueError("Review the record parser and the payload adapter")
    for scan in PAYLOAD_SCANS:
        helpers = {name.split(".")[0] for name in reachable_functions(edges, set(), scan)}
        if "DNS_Name_skip_bytes" not in helpers or "ism_parser_workspace_alloc" in helpers:
            raise ValueError(f"Review the allocation calls in the payload validator {scan}")


def check_worker_call(code):
    # Check the stack pointer and the conditional branch in the reviewed x86-64 build.
    calls = re.findall(r"^\s*(\w+):\s+(call|j[a-z]+)\s+\S+ <" + ENTRY + r">", code, re.M)
    body = re.search(r"^\w+ <" + WORKER + r">:\n(.*?)(?:\n\n|\Z)", code, re.M | re.S)
    if not body or len(calls) != 1 or calls[0][1] != "call" or f"<{ENTRY}>" not in body[1]:
        raise ValueError("The server must call the parser once from the worker adapter.")
    before = body[1].split(f"<{ENTRY}>")[0].rsplit("\n", 1)[0]
    required = {"pthread_getattr_np", "pthread_attr_getstack", "pthread_attr_getguardsize"}
    if not required <= set(re.findall(r"call\s+\w+ <(\w+)@plt>", before)):
        raise ValueError("The worker must check the stack bounds and guard size.")
    sample = re.search(r"\bmov\s+%rsp,(%\w+)\n", before)
    if not sample:
        raise ValueError("Review the stack check before the parser call.")
    instructions = before[sample.end():]
    if re.search(r"\b(?:push\w*|pop\w*|call|enter|leave|jmp)\b|,%[er]sp\b", instructions):
        raise ValueError("Review the stack check before the parser call.")
    threshold = hex(STACK_LIMIT + STACK_RESERVE - 1)
    guard = re.search(r"\bcmp\s+\$" + threshold + "," + sample[1]
                      + r"\n(?:\s*\w+:\s+mov\s+.*\n)?\s*\w+:\s+jbe\s+(\w+)\b", instructions)
    if not guard:
        raise ValueError("The worker must reserve 16 KiB in addition to the parser stack.")
    if int(guard[1], 16) <= int(calls[0][0], 16):
        raise ValueError("The worker must skip the parser when the stack is too small.")


def check_server_callback(code, callback_name):
    def body(name):
        matches = re.findall(r"^\w+ <" + re.escape(name) + r">:\n(.*?)(?:\n\n|\Z)", code, re.M | re.S)
        if len(matches) != 1:
            raise ValueError(f"The server callback must identify one function. {name}")
        return matches[0]

    entry = body(callback_name)
    if callback_name != LOOPBACK and f"<{LOOPBACK}>:" in code:
        raise ValueError("Use the loopback callback for the test executable.")
    if callback_name != RUNTIME and not re.search(r"\b(?:call|jmp)\s+\w+ <" + RUNTIME + ">", entry):
        raise ValueError("The server must use the runtime callback or call it directly.")
    worker = body(WORKER)
    after = worker.partition(f"<{ENTRY}>")[2]
    if not re.search(r"\bcall\s+\w+ <ism_parser_worker_observe>", after):
        raise ValueError("The worker must call the stack observer after the parser.")


def check_binary(binary, frames, edges, aliases, indirect, server=False, callback_name=LOOPBACK):
    check_library(binary, server)
    resolve_aliases(binary, frames, edges, aliases)
    reachable = reachable_functions(edges, aliases)
    code = subprocess.check_output(["objdump", "-d", "--no-show-raw-insn", binary], text=True)
    if server:
        check_worker_call(code)
        check_server_callback(code, callback_name)
        symbols = subprocess.check_output(["nm", "-a", binary], text=True)
        names = {line.split()[-1] for line in symbols.splitlines() if len(line.split()) >= 2}
        helpers = PAYLOAD_SCANS | {PAYLOAD_COPY, QUESTIONS, RECORDS, "DNS_Protocol_Payload_bytes_of_payload"}
        if not helpers | {PULSE, RUNTIME, callback_name} <= names:
            raise ValueError("The server requires the parser and the MsQuic stream callback.")
        check_symbols(names - helpers, ingress=True, guarded=True, parser=True)
    calls = defaultdict(set)
    linked_indirect = Counter()
    seen = set()
    caller = None
    for line in code.splitlines():
        symbol = re.match(r"^\w+ <(.*)>:", line)
        if symbol:
            caller = symbol[1].removesuffix(".cold")
            seen.add(caller)
        if caller not in reachable:
            continue
        branch = re.search(r"\b(call|j[a-z]+)\s+(\S+)(.*)", line)
        if not branch:
            continue
        if branch[2].startswith("*"):
            if branch[1] == "call":
                calls[caller].add("__indirect_call")
                linked_indirect[caller] += 1
            # The reviewed x86-64 build uses jump tables for local switch statements.
            elif caller not in SWITCHES or not re.fullmatch(r"\*0x[0-9a-f]+\(,%\w+,8\)", branch[2]):
                raise ValueError(f"Unexpected indirect jump in {caller}")
            continue
        target = branch[3].strip().strip("<>").split("@")[0].split("+")[0].removesuffix(".cold")
        if branch[1] == "call" or target != caller:
            calls[caller].add(target)
    for name, node in reachable.items():
        expected = set()
        for callee in edges[node]:
            if callee in aliases:
                callee, = edges[callee]
            target = callee.rsplit(":", 1)[-1]
            if target in {"ism_parser_validate", "DefaultErrorHandler"}:
                target = "__indirect_call"
            expected.add(target)
        if name not in seen or expected != calls[name]:
            raise ValueError(f"Linked calls differ from GCC at {name}: {calls[name] ^ expected}")
        # The compiler can merge identical calls in different branches.
        if linked_indirect[name] > indirect[node]:
            raise ValueError(f"Review the indirect calls in {name}")
    if edges["DNSProtocolEverParseError"]:
        raise ValueError("The error hook must return without calling other functions")


def assess(frames, edges, questions, records, selected):
    # The source review in docs/PULSE_PARSER_RESOURCES.md establishes these depth limits.
    depths = {
        "DNS_Name_dns_name_length": 128,
        "DNS_Name_parse_qname_bounded": 129,
        "DNS_Name_parse_qname_compressed_bounded": 129,
        "DNS_Name_scan_wire_name_until": 129,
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
            # GCC can split a recursive function into a wrapper and a recursive part.
            name = re.sub(r"\.part\.\d+$", "", name)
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


def stack_bounds(reports, binary=None, server=False, callback_name=LOOPBACK):
    frames, edges = read_graph(reports, binary, server, callback_name)
    check_wire_scan(edges)
    check_payload_scans(edges)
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
    results = {}
    for label, questions, records, selected in cases:
        bounds = assess(frames, edges, questions, records, selected)
        largest = bounds.pop("project") + RED_ZONE
        if binary:
            for name, cost in RECOVERY.items():
                bounds[name] += cost
                largest = max(largest, bounds[name])
            for name in DIAGNOSTICS:
                bounds.pop(name, None)
        if largest > STACK_LIMIT:
            raise ValueError("The stack bound exceeds 64 KiB")
        results[label] = largest, bounds
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    binaries = parser.add_mutually_exclusive_group()
    binaries.add_argument("--release-binary", type=Path)
    binaries.add_argument("--server-binary", type=Path)
    parser.add_argument("reports", type=Path, nargs="+")
    args = parser.parse_args()
    binary = args.release_binary or args.server_binary
    results = stack_bounds(args.reports, binary, args.server_binary is not None)
    if args.server_binary:
        print(f"MsQuic {MSQUIC_BUILD_ID} | {STACK_RESERVE} bytes of platform reserve")
    if binary:
        print(f"glibc {LIBC_BUILD_ID} | eager binding | shell error hook")
    else:
        print("Project frames exclude external library code.")
    for label, (largest, bounds) in results.items():
        print(f"{label} | bound <= {largest} bytes | available >= {STACK_LIMIT - largest} bytes")
        for endpoint, size in sorted(bounds.items()):
            print(f"  {endpoint} <= {size} bytes")


if __name__ == "__main__":
    main()
