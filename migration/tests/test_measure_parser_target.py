"""Check the static and live evidence for a parser executable."""

import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import measure_parser_target as target
import parser_stack as stack


def sample(length=33, available=65536):
    return f"The Pulse parser accepted {length} bytes with {available} bytes of stack available.\n"


class ServerCallbackTests(unittest.TestCase):
    def test_require_the_named_callback_and_the_observer(self):
        code = f"""10 <server_callback>:
  10: call 20 <{stack.RUNTIME}>

20 <{stack.RUNTIME}>:
  20: ret

30 <{stack.WORKER}>:
  30: call 40 <{stack.ENTRY}>
  31: call 50 <ism_parser_worker_observe>
"""
        stack.check_server_callback(code, "server_callback")
        stack.check_server_callback(code, stack.RUNTIME)
        for name in ("missing", "server_.*", stack.LOOPBACK):
            with self.assertRaises(ValueError):
                stack.check_server_callback(code, name)
        for old in (stack.RUNTIME, "ism_parser_worker_observe", stack.ENTRY):
            with self.subTest(old=old), self.assertRaises(ValueError):
                stack.check_server_callback(code.replace(old, "other"), "server_callback")
        loopback = code.replace("server_callback", stack.LOOPBACK)
        stack.check_server_callback(loopback, stack.LOOPBACK)
        with self.assertRaisesRegex(ValueError, "loopback"):
            stack.check_server_callback(loopback, stack.RUNTIME)


class MeasurementTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.binary = Path(directory.name) / "test server"
        self.binary.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + b"\x3e\x00")
        self.report = Path(directory.name) / "parser.ci"
        self.report.write_bytes(b"frames")
        self.options = dict(binary=self.binary, reports=[self.report], target="host",
                            callback=stack.LOOPBACK, arguments=["a b"], runs=1, timeout=30)
        for name, value in (("system", "Linux"), ("machine", "x86_64"), ("platform", "test")):
            p = patch.object(target.platform, name, return_value=value)
            p.start()
            self.addCleanup(p.stop)

    @patch.object(stack, "stack_bounds", return_value={"question": (31160, {})})
    @patch.object(subprocess, "check_output")
    def test_record_each_run_and_lowest_post_reserve_value(self, run, bounds):
        run.side_effect = [sample(12, 70000) + sample(65535), sample(20, 80000)]
        result = target.measure(**dict(self.options, runs=2, callback="server_callback"))
        bounds.assert_called_once_with([self.report], self.binary, server=True, callback_name="server_callback")
        self.assertEqual(run.call_args.args[0], [self.binary.resolve(), "a b"])
        self.assertEqual(run.call_args.kwargs["timeout"], 30)
        self.assertFalse(result["loopback"])
        self.assertEqual(result["bounds_bytes"], {"question": 31160})
        self.assertEqual(result["minimum_available_after_reserve"], 65536)
        self.assertEqual([len(r) for r in result["runs"]], [2, 1])
        for path in (self.binary, self.report):
            self.assertEqual(result["sha256"][str(path)], hashlib.sha256(path.read_bytes()).hexdigest())

    @patch.object(subprocess, "check_output")
    @patch.object(stack, "stack_bounds", side_effect=ValueError("bounds"))
    def test_refuse_to_run_an_unchecked_binary(self, bounds, run):
        for changes in ({"runs": 0}, {"timeout": -1}, {"target": " "}, {"reports": []},
                        {"reports": [self.report, self.report]}):
            with self.assertRaises(ValueError):
                target.measure(**dict(self.options, **changes))
        bounds.assert_not_called()
        with self.assertRaisesRegex(ValueError, "bounds"):
            target.measure(**self.options)
        run.assert_not_called()

    @patch.object(stack, "stack_bounds", return_value={"question": (31160, {})})
    def test_reject_incomplete_or_invalid_observations(self, _):
        for output in ("", "noise", sample(11), sample(65536), sample(33, 65535),
                       sample(32), sample() * 2, sample() + "incomplete"):
            with self.subTest(output=output), patch.object(subprocess, "check_output", return_value=output):
                with self.assertRaises(ValueError):
                    target.measure(**self.options)
        with patch.object(subprocess, "check_output", side_effect=[sample(), ""]):
            with self.assertRaises(ValueError):
                target.measure(**dict(self.options, runs=2))

    @patch.object(stack, "stack_bounds", return_value={"question": (31160, {})})
    def test_reject_changes_during_measurement(self, _):
        for path in (self.report, self.binary):
            def change(*args, **kwargs):
                path.write_bytes(b"changed")
                return sample()
            with patch.object(subprocess, "check_output", side_effect=change):
                with self.assertRaisesRegex(ValueError, "changed"):
                    target.measure(**self.options)
