"""Check the generated C files and linked binaries for the retired security models."""

import argparse
from pathlib import Path
import re
import subprocess

from check_runtime_independence import check_minimal_helpers


RETIRED = re.compile(r"\b(?:DNS_Security_(?:Gateway|Handshake)|EverCrypt_(?:AEAD|Cipher))(?:_|\b)")


def check_generated(directory):
    manifest = (directory / "Makefile.include").read_text()
    for key in ("ALL_C_FILES", "ALL_H_FILES"):
        entry = re.search(rf"^{key}=(.+)$", manifest, re.MULTILINE)
        if not entry or not entry[1].split():
            raise ValueError(f"KaRaMeL omitted the list of generated files: {key}")
        for name in entry[1].split():
            if RETIRED.search(name) or RETIRED.search((directory / name).read_text()):
                raise ValueError(f"The output contains a retired security symbol: {name}")


def check_binary(path):
    output = subprocess.check_output(["nm", "-a", str(path)], text=True)
    symbols = {line.split()[-1] for line in output.splitlines() if len(line.split()) >= 2}
    if "main" not in symbols:
        raise ValueError(f"The binary lacks a main symbol: {path}")
    check_minimal_helpers(symbols)
    for name in symbols:
        if RETIRED.search(name):
            raise ValueError(f"The binary contains a retired security symbol: {path}: {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--generated", type=Path)
    source.add_argument("--binary", type=Path)
    args = parser.parse_args()
    try:
        if args.generated:
            check_generated(args.generated)
        else:
            check_binary(args.binary)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
