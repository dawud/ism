"""Check the library, callback, and compiler assumptions for the parser stack."""

from collections import defaultdict
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import parser_stack as stack


class ParserStackTests(unittest.TestCase):
    @patch.dict("os.environ", {}, clear=True)
    def test_require_eager_binding_and_reviewed_library(self):
        dynamic = "(NEEDED) Shared library: [libc.so.6]\n"
        with patch("subprocess.check_output", return_value=dynamic):
            with self.assertRaisesRegex(ValueError, "eager binding"):
                stack.check_library("parser")
        outputs = [dynamic + "BIND_NOW", " U _setjmp@GLIBC_2.2.5\n U longjmp@GLIBC_2.2.5\n",
                   "libc.so.6 => /lib64/libc.so.6 (0x1234)", "Build ID: 000000\n"]
        with patch("subprocess.check_output", side_effect=outputs):
            with self.assertRaisesRegex(ValueError, "library changed"):
                stack.check_library("parser")

    @patch.dict("os.environ", {}, clear=True)
    def test_only_server_can_link_reviewed_msquic(self):
        dynamic = "(NEEDED) Shared library: [libmsquic.so.2]\n(NEEDED) Shared library: [libc.so.6]\nBIND_NOW"
        imports = (" U _setjmp@GLIBC_2.2.5\n U longjmp@GLIBC_2.2.5\n"
                   " U MsQuicOpenVersion@msquic\n U MsQuicClose@msquic\n")
        libraries = "libmsquic.so.2 => /opt/msquic/lib/libmsquic.so.2\nlibc.so.6 => /lib64/libc.so.6\n"
        outputs = [dynamic, imports, libraries, f"Build ID: {stack.MSQUIC_BUILD_ID}\n",
                   f"Build ID: {stack.LIBC_BUILD_ID}\n"]
        with patch("subprocess.check_output", side_effect=outputs):
            stack.check_library("server", server=True)
        with patch("subprocess.check_output", return_value=dynamic):
            with self.assertRaisesRegex(ValueError, "library bindings"):
                stack.check_library("standalone")
        for index, value in [(0, dynamic.replace("libc", "extra")), (1, imports.replace("MsQuicClose", "stub")),
                             (2, libraries.replace("/opt", "/tmp")), (3, "Build ID: 123\n"), (4, "Build ID: 123\n")]:
            altered = outputs.copy()
            altered[index] = value
            with self.subTest(index=index), patch("subprocess.check_output", side_effect=altered):
                with self.assertRaises(ValueError):
                    stack.check_library("server", server=True)

    def test_guard_before_the_only_parser_call(self):
        code = f"""10 <{stack.WORKER}>:
  10: call 50 <pthread_getattr_np@plt>
  11: call 60 <pthread_attr_getstack@plt>
  12: call 70 <pthread_attr_getguardsize@plt>
  13: mov %rsp,%rdx
  14: sub %rsi,%rdx
  15: cmp $0x13fff,%rdx
  16: jbe 20 <{stack.WORKER}+0x10>
  17: call 80 <{stack.ENTRY}>
  20: ret
"""
        stack.check_worker_call(code)
        for old, new in [("pthread_attr_getstack", "other"), ("%rsp", "%rbp"), ("0x13fff", "0xffff"),
                         ("jbe", "ja"), ("jbe 20", "jbe 17"), ("sub %rsi,%rdx", "push %rbx"),
                         ("sub %rsi,%rdx", "sub $0x18,%rsp"), ("sub %rsi,%rdx", "call 30 <other>"),
                         (stack.WORKER, "other"), ("call 80", "jmp 80"), ("ret", f"call 80 <{stack.ENTRY}>")]:
            with self.subTest(old=old, new=new), self.assertRaises(ValueError):
                stack.check_worker_call(code.replace(old, new))

    def test_alias_requires_same_address(self):
        frames = {"target": 32}
        edges = {"alias": {"target"}}
        with patch("subprocess.check_output", return_value="10 t target\n20 t alias\n"):
            with self.assertRaisesRegex(ValueError, "compiler alias"):
                stack.resolve_aliases("parser", frames, edges, {"alias"})
        with patch("subprocess.check_output", return_value="10 t target\n10 t alias\n"):
            stack.resolve_aliases("parser", frames, edges, {"alias"})
        self.assertEqual(frames["alias"], 0)

    def test_wire_scan_rejects_indirect_byte_split(self):
        edges = defaultdict(set)
        edges["DNS_Name_scan_wire_questions"].add("DNS_Name_scan_wire_records")
        edges["DNS_Name_scan_wire_records"].add("DNS_Name_skip_bytes.part.0")
        stack.check_wire_scan(edges)
        edges["DNS_Name_scan_wire_records"].add("parser.c:split_bytes")
        with self.assertRaisesRegex(ValueError, "temporary byte lists"):
            stack.check_wire_scan(edges)

    def test_payload_scans_reject_allocations_and_missing_copy(self):
        edges = defaultdict(set)
        edges[stack.RECORDS].update(stack.PAYLOAD_SCANS)
        for scan in stack.PAYLOAD_SCANS:
            edges[scan].add("DNS_Name_skip_bytes.part.0")
        with self.assertRaisesRegex(ValueError, "payload adapter"):
            stack.check_payload_scans(edges)
        edges[stack.RECORDS].add(stack.PAYLOAD_COPY)
        stack.check_payload_scans(edges)
        for scan in stack.PAYLOAD_SCANS:
            edges[scan].add("parser.c:copy")
            edges["parser.c:copy"].add("ism_parser_workspace_alloc")
            with self.assertRaisesRegex(ValueError, "payload validator"):
                stack.check_payload_scans(edges)
            edges[scan].remove("parser.c:copy")

    def test_split_recursion_counts_wrapper_once(self):
        name = "DNS_Name_scan_wire_name_until"
        part = name + ".part.0"
        frames = {stack.ENTRY: 320, name: 32, part: 112}
        edges = {stack.ENTRY: {name}, name: {part}, part: {part}}
        bounds = stack.assess(frames, edges, 2, 2, False)
        self.assertEqual(bounds["project"], 320 + 32 + 129 * 112)

    def test_unknown_cleanup_call_in_linked_code(self):
        code = f"000010 <{stack.ENTRY}>:\n  10: call 20 <__pthread_register_cancel@plt>\n"
        with patch.object(stack, "check_library"), patch("subprocess.check_output", side_effect=["", code]):
            with self.assertRaisesRegex(ValueError, "__pthread_register_cancel"):
                stack.check_binary("parser", {stack.ENTRY: 16}, defaultdict(set), set(), {})

    def test_unreviewed_diagnostic_call(self):
        with patch.object(stack, "expression_at", return_value='printf("error");'):
            with self.assertRaisesRegex(ValueError, "Unexpected library call"):
                stack.check_library_call("workspace-parser", "printf", "parser.c:1:1")
