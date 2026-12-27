"""Build the Pulse candidate with only the F* inputs in the candidate inventory."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def stage(root, work, modules):
    candidates = {Path(name) for name, info in modules.items() if info["candidate_verified"]}
    if not candidates:
        raise ValueError("The candidate inventory is empty.")
    inputs = candidates | {Path("Makefile"), Path("migration/toolchain.lock")}
    for pattern in ("migration/*.mk", "migration/*.py", "migration/c/*.c", "migration/c/*.h"):
        inputs.update(path.relative_to(root) for path in root.glob(pattern))
    for path in inputs:
        (work / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / path, work / path)
    return candidates, inputs


def check_coverage(candidates, obj):
    expected = {path.name + ".checked" for path in candidates}
    actual = {path.name for path in obj.rglob("*.checked") if path.stat().st_size}
    if expected != actual:
        raise ValueError(f"Candidate proof coverage differs. Missing {sorted(expected - actual)}, "
                         f"unexpected {sorted(actual - expected)}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    root = Path.cwd()
    modules = json.loads((args.directory / "inventory.json").read_text())["modules"]
    with tempfile.TemporaryDirectory(prefix="ism-candidate-") as directory:
        work = Path(directory)
        candidates, inputs = stage(root, work, modules)
        env = os.environ.copy()
        for key in ("MAKEFLAGS", "MAKEOVERRIDES", "MFLAGS", "GNUMAKEFLAGS"):
            env.pop(key, None)
        subprocess.run(["make", "-j2", "candidate-products", f"MANIFEST_ROOT={root}",
                        "CANDIDATE_DIST_DIR=dist/products", "CANDIDATE_LANE=proofs"],
                       cwd=work, env=env, check=True)
        check_coverage(candidates, work / "obj")
        for path in inputs:
            if (work / path).read_bytes() != (root / path).read_bytes():
                raise ValueError(f"The source changed during the build. Repeat the build for {path}.")
        shutil.copytree(work / "dist/products", args.directory, dirs_exist_ok=True)
        print(f"The isolated build verified {len(candidates)} candidate inputs.")


if __name__ == "__main__":
    main()
