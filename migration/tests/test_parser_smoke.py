from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parser_smoke import check_signatures


class ParserSignatureTests(unittest.TestCase):
    def setUp(self):
        self.byte = "typedef uint8_t BOOLEAN;"
        self.header = "".join(
            f"BOOLEAN DnsprotocolCheckDnsCase{i}(uint32_t count, uint8_t *base, uint32_t len);\n"
            for i in range(23))
        self.interface = "".join(
            f"#define DNS_Protocol_Parser_EverParseRuntime_check_dns_case{i}_code DnsprotocolCheckDnsCase{i}\n"
            f"val check_dns_case{i}_code :\n"
            "  count:FStar.UInt32.t ->\n  base:buffer FStar.UInt8.t ->\n  len:FStar.UInt32.t ->\n"
            "  ValidatorResult FStar.UInt8.t base len\n"
            for i in range(23))

    def test_all_declarations_match(self):
        self.assertEqual(len(check_signatures(self.header, self.interface, self.byte)), 23)

    def test_wrong_width_or_order_fails(self):
        with self.assertRaisesRegex(ValueError, "one byte"):
            check_signatures(self.header, self.interface, "typedef uint32_t BOOLEAN;")
        for field in ("uint16_t count", "uint32_t extra, uint32_t count", "uint32_t renamed"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                check_signatures(self.header.replace("uint32_t count", field, 1), self.interface, self.byte)
        with self.assertRaisesRegex(ValueError, "signature"):
            check_signatures(self.header, self.interface.replace("UInt8.t base len", "UInt32.t base len", 1),
                             self.byte)

    def test_missing_duplicate_or_swapped_targets_fail(self):
        for header in (self.header.split("\n", 1)[1], self.header.replace("DnsCase22", "DnsCase21")):
            with self.assertRaises(ValueError):
                check_signatures(header, self.interface, self.byte)
        swapped = self.interface.replace("DnsCase22", "TEMP").replace("DnsCase21", "DnsCase22")
        with self.assertRaisesRegex(ValueError, "mapping"):
            check_signatures(self.header, swapped.replace("TEMP", "DnsCase21"), self.byte)
