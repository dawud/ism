"""Test the M5 CPU sample counts and classification of inlined functions."""

from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import profile_runtime as profiler


class ProfileTests(unittest.TestCase):
    def test_require_fixed_addresses_and_debug_info_for_each_adapter(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "measure-runtime"
            binary.write_bytes(b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00")
            with self.assertRaisesRegex(ValueError, "fixed-address"):
                profiler.check_binary(binary)
            binary.write_bytes(b"\x7fELF\x02\x01" + bytes(10) + b"\x02\x00")
            symbols = sorted(profiler.DEBUG_SYMBOLS)
            nm = "".join(f"{i:x} T {name}\n" for i, name in enumerate(symbols))
            frames = "".join(f"0x{i:x}\n{name}\nsource.c:1\n" for i, name in enumerate(symbols))
            with patch.object(profiler, "check_symbols") as check, \
                    patch.object(profiler, "output", side_effect=[nm, frames.replace("source.c:1", "??:0", 1)]):
                with self.assertRaisesRegex(ValueError, "cc -g"):
                    profiler.check_binary(binary)
                check.assert_called_once_with(set(symbols), guarded=True)

    def test_inlined_ranges_do_not_count_as_table_conversion(self):
        frames = """0x00001000
ism_response_range_ok
pulse_response_ranges.h:15
ism_response_disjoint
pulse_response_ranges.h:21
ism_pulse_decode_table
pulse_table_decode.h:22
ism_pulse_worker_dispatch
ism_pulse_worker.c:28
0x00001010
ism_pulse_decode_phase
pulse_phase_decode.h:10
ism_pulse_decode_table
pulse_table_decode.h:23
0x00001020
disjoint
ism_pulse_ingress.c:46
0x00001030
ism_pulse_table_snapshot
pulse_table_adapter.c:11
0x00001040
ism_pulse_phase_to_wire
pulse_stream_adapter.c:21
ism_pulse_table_snapshot
pulse_table_adapter.c:29
0x00001050
main
measure_runtime.c:54
"""
        binary = Path("/some path/measure-runtime")
        lines = [f" {ip:x} ({binary})" for ip in range(0x1000, 0x1060, 16)]
        with patch.object(profiler, "output", return_value=frames):
            report = profiler.summarize(binary, "\n".join(lines + [lines[0], " 1000 (/lib/libc.so)"]))
        self.assertEqual(report["samples"], 8)
        self.assertEqual(report["counts"], dict.fromkeys(profiler.GROUPS, 1) | {"table_ranges": 2})
        self.assertEqual(report["percent"]["table_ranges"], 25)
        self.assertEqual(sum(report["percent"].values()), 100)

    def test_reject_empty_or_incomplete_traces(self):
        for samples in ("", "1 (/lib/libc.so)"):
            with self.assertRaisesRegex(ValueError, "No samples"):
                profiler.summarize(Path("/binary"), samples)
        for frames in ("0x1\n", "0x2\nmain\nmeasure_runtime.c:50\n", "0x1\nmain\n"):
            with patch.object(profiler, "output", return_value=frames), self.assertRaises(ValueError):
                profiler.summarize(Path("/binary"), "1 (/binary)")

    def test_reject_mixed_or_short_workloads(self):
        header = "header 250.0 ns/op\n"
        for run in (header * 8, header * 9 + "question 300.0 ns/op\n"):
            with patch.object(profiler, "output", return_value=run), self.assertRaises(ValueError):
                profiler.profile(Path("/binary"), "header", "perf.data")

    def test_measurement_preserves_zero_counts_and_uses_median(self):
        times = "".join(f"question {n}.0 ns/op\n" for n in (1, 2, 6, 4, 8, 3, 5, 7, 100))
        frames = "0x1\nism_pulse_table_snapshot\npulse_table_adapter.c:11\n"
        with patch.object(profiler, "output", side_effect=[times, "1 (/binary)", frames]) as run:
            report = profiler.profile(Path("/binary"), "question", "perf.data")
        self.assertEqual(run.call_args_list[0].args[-1], "question")
        self.assertEqual(report["median_ns_per_op"], 5)
        self.assertEqual(report["counts"]["table_ranges"], 0)
        self.assertEqual(report["percent"]["table_snapshot"], 100)
