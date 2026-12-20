"""Check the allocation formulas against the stable and Pulse parsers."""

import struct
import subprocess
import sys
from pathlib import Path


LIMIT = 2 * 1024 * 1024
MAX_INPUT = 65535
MAX_QUESTION = (3,) + (1,) * 125
LONG_QUESTION = (1,) * 127
TRIAL_OWNER = (1,) * 4 + (3,) + (1,) * 121


# The source review in docs/PULSE_PARSER_RESOURCES.md gives the allocation counts.
def align(n):
    return (n + 15) // 16 * 16


def split(n):
    return 32 * (n + 1)


def decoded(name):
    return 32 * (1 + sum(size + 2 for size in name))


def scan_name(name):
    return 32 * len(name) + 48


def check_bounds():
    # The bounds use the sizes and counts in docs/PULSE_PARSER_RESOURCES.md.
    short = 1100
    name = decoded(LONG_QUESTION)
    scan = scan_name(LONG_QUESTION)
    small = (16 * (short + 1) + 70 * name + 10 * (24 * short + 512)
             + 8192 + 34 * short + 1024)
    # The upper bounds allow a payload as large as the entire packet.
    base = 16 * (MAX_INPUT + 1) + 376 + align(MAX_INPUT)
    pointer = base + 2 * (split(4) + 48) + 3 * (2 * name + scan + 48 + 32)
    edns = base + 3 * 32 + 48 + 32 + 3 * name + 2 * split(4) + scan
    plain = base + 8 * split(4) + 17 * name + 48 + 2 * (2 * scan + 32) + 64
    if max(small, pointer, edns, plain) > LIMIT:
        raise ValueError("Review the allocation bound for accepted packets")
    print(f"Accepted packets | up to {MAX_INPUT} bytes | short {small} | "
          f"uncompressed {plain} | OPT {edns} | pointer {pointer}")


def answer_size(payload, question=(), owner=(), *, pointer=None, trial=False):
    q = 1 + sum(size + 1 for size in question)
    o = 2 if pointer is not None else 1 + sum(size + 1 for size in owner)
    n = 26 + q + o + payload
    cost = 16 * (n + 1) + 376 + align(payload)
    question_cost = decoded(question)
    owner_cost = decoded(owner)
    scan = scan_name(question) + (48 if pointer is not None else scan_name(owner)) + 32
    if pointer is not None:
        return cost + 2 * (split(4) + 48) + 3 * (question_cost + decoded(question[pointer:]) + scan)
    cost += 8 * (split(4) + question_cost + owner_cost) + question_cost + 48 + scan
    # The first owner test can scan the entire message even when the owner has no pointer.
    if trial:
        cost += scan + (32 if not owner else 64 if owner[0] == 1 else 0)
    return cost


def opt_size(lengths, question=None):
    p = sum(k + 4 for k in lengths)
    n = 23 + p
    cost = 344 + 3 * 32 + 48 + 32 + align(p)
    if question is not None:
        n += 5 + sum(size + 1 for size in question)
        cost += 32 + 3 * decoded(question) + 2 * split(4) + scan_name(question)
    return 16 * (n + 1) + cost


def wire_name(lengths):
    return b"".join(bytes([size]) + b"a" * size for size in lengths) + b"\0"


def answer(size, question=(), owner=(), *, pointer=None, txt=False, first=0):
    qname = wire_name(question)
    if pointer is None:
        wire_owner = wire_name(owner)
    else:
        offset = 12 + sum(length + 1 for length in question[:pointer])
        wire_owner = struct.pack(">H", 0xc000 | offset)
    prefix = bytes.fromhex("123481800001000100000000") + qname + bytes.fromhex("00010001")
    header = struct.pack(">HHIH", 16 if txt else 65280, 1, 60, size)
    if txt:
        blocks, tail = divmod(size, 256)
        data = (b"\xff" + bytes(255)) * blocks
        if tail:
            data += bytes([tail - 1]) + bytes(tail - 1)
    else:
        data = bytes([first]) + bytes(size - 1)
    if owner == TRIAL_OWNER and pointer is None:
        # The trial reads its length from the last two data bytes of the three-byte label.
        length = len(wire_owner) + len(header) + size - 12
        wire_owner = wire_owner[:10] + struct.pack(">H", length) + wire_owner[12:]
    record = wire_owner + header + data
    trial = int.from_bytes(record[10:12], "big") == len(record) - 12
    demand = answer_size(size, question, owner, pointer=pointer, trial=trial)
    return prefix + record, demand


def opt(lengths, question=None):
    data = b"".join(struct.pack(">HH", 65000, size) + bytes(size) for size in lengths)
    prefix = struct.pack(">6H", 0x1234, 256, int(question is not None), 0, 0, 1)
    if question is not None:
        prefix += wire_name(question) + bytes.fromhex("00010001")
    record = struct.pack(">BHHIH", 0, 41, 1232, 0, len(data))
    return prefix + record + data, opt_size(lengths, question)


def check(directory, label, packet, expected=None, accepted=True):
    def run(exe, *args):
        result = subprocess.run([directory / exe, *args], input=packet, capture_output=True, check=True)
        return result.stdout.splitlines(), int(result.stderr or 0)

    if len(packet) > MAX_INPUT:
        raise ValueError(f"{label}: input exceeds the parser limit")
    stable, _ = run("stable")
    pulse, demand = run("pulse", "--measure")
    if pulse != stable or not pulse or pulse[-1].partition(b" ")[0] != (b"packet" if accepted else b"none"):
        raise ValueError(f"{label}: unexpected parser result")
    if expected is not None and demand != expected:
        raise ValueError(f"{label}: expected {expected} bytes, measured {demand}")

    if demand > LIMIT:
        raise ValueError(f"{label}: the test packet exceeds the full workspace")
    for capacity in sorted({LIMIT, demand, demand - 1}):
        bounded, used = run("workspace", "--capacity", str(capacity))
        if demand <= capacity:
            if bounded != pulse or used != (demand if accepted else 0):
                raise ValueError(f"{label}: unexpected workspace result at {capacity} bytes")
        elif used or not bounded or bounded[-1] != b"exhausted" or bounded[:-1] not in ([], pulse[:-1]):
            raise ValueError(f"{label}: expected exhaustion at {capacity} bytes")
    print(f"{label} | input {len(packet)} | demand {demand} | {LIMIT - demand:+} bytes")
    return demand


def check_name_payloads(directory):
    # The final pointer selects the root of the question.
    name = wire_name(MAX_QUESTION)[:-1] + b"\xc0\x0c"
    prefix = bytes.fromhex("1234818000010001000000000000010001c00c")
    for rtype, data in (
        (2, name), (5, name), (12, name), (15, bytes(2) + name),
        (33, bytes(6) + name), (6, name * 2 + bytes(20)),
    ):
        for size in (len(data), len(data) + 1, MAX_INPUT - len(prefix) - 10):
            header = struct.pack(">HHIH", rtype, 1, 60, size)
            packet = prefix + header + data + bytes(size - len(data))
            check(directory, f"record type {rtype}", packet, accepted=size == len(data))


def assess(directory):
    check_bounds()
    check_name_payloads(directory)
    # The previous workspace limits remain regression cases.
    for label, factory, last in (
        ("opaque", answer, 42740),
        ("TXT", lambda n: answer(n, txt=True), 18533),
        ("pointer", lambda n: answer(n, pointer=0), 42760),
        ("pointer TXT", lambda n: answer(n, pointer=0, txt=True), 18541),
        ("long name TXT", lambda n: answer(n, MAX_QUESTION, pointer=0, txt=True), 17753),
        ("trial TXT", lambda n: answer(n, LONG_QUESTION, TRIAL_OWNER, txt=True), 16484),
        ("one option", lambda n: opt([n]), 18382),
        ("small options", lambda n: opt([1] * n), 3607),
    ):
        for size in (last, last + 1):
            check(directory, label, *factory(size))

    check(directory, "no trial TXT", *answer(MAX_INPUT - 536, LONG_QUESTION, LONG_QUESTION, txt=True))
    check(directory, "suffix", *answer(MAX_INPUT - 283, LONG_QUESTION, pointer=1, txt=True))
    check(directory, "previous limit", *answer(9765 - 283, MAX_QUESTION, pointer=0, txt=True))
    check(directory, "owner trial", *answer(25700, first=99))
    check(directory, "same length", *answer(25700))
    check(directory, "long names", *answer(24500, MAX_QUESTION, LONG_QUESTION))
    check(directory, "option padding", *opt([0, 1, 15, 16, 17, 9000], MAX_QUESTION))
    check(directory, "empty OPT", *opt([]))
    check(directory, "maximum opaque", *answer(MAX_INPUT - 28))
    check(directory, "maximum pointer TXT", *answer(MAX_INPUT - 283, MAX_QUESTION, pointer=0, txt=True))
    check(directory, "maximum OPT", *opt([MAX_INPUT - 27]))
    check(directory, "maximum OPT with question", *opt([0] * ((MAX_INPUT - 283) // 4), LONG_QUESTION))
    check(directory, "no subset", bytes(MAX_INPUT), 16 * (MAX_INPUT + 1), accepted=False)
    for size in (16385, 32769):
        packet, _ = answer(size, pointer=0, txt=True)
        check(directory, "invalid TXT", packet[:-1] + b"\xff", accepted=False)

    size = MAX_INPUT - 536
    packet, demand = answer(size, LONG_QUESTION, TRIAL_OWNER, txt=True)
    check(directory, "maximum trial TXT", packet, demand)
    check(directory, "empty strings", packet[:536] + bytes(size), demand)
    check(directory, "truncated string", packet[:536] + bytes(size - 1) + b"\xff", accepted=False)
    packet, demand = opt([0] * ((MAX_INPUT - 23) // 4))
    check(directory, "empty options", packet, demand)
    check(directory, "truncated option", packet[:-1] + b"\x01", accepted=False)


if __name__ == "__main__":
    assess(Path(sys.argv[1]))
