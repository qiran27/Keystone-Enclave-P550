"""Fingerprint Group source inputs independently of checkout paths and timestamps."""
import hashlib
from fnmatch import fnmatchcase
from pathlib import Path

root = Path(__file__).resolve().parents[1] / "sources/keystone-group-p550"
parts = ("sm", "sdk", "linux-keystone-driver", "runtime", "group-pmp-test")
for name in ("CMakeLists.txt", "sm/src/platform/p550/platform.c", "sdk/include/shared/sm_call.h",
             "linux-keystone-driver/keystone-group.c", "runtime/CMakeLists.txt",
             "group-pmp-test/host/group-pmp-test-runner.cpp"):
    if not (root / name).is_file():
        raise SystemExit(f"Missing local P550 source: {root / name}. Copy the complete adapted Group tree.")
digest = hashlib.sha256()
# Skip optional datasets, redundant archives and previous host/firmware outputs.
excluded = (
    "sm/tools/fw_*.bin", "sm/tools/fw_*.elf", "sm/tools/hashgen",
    "sm/tests/cmocka/*.a", "group-pmp-test/sqlite-bench-master/build/*",
    "group-pmp-test/sqlite-bench-master/build-codex/*",
    "group-pmp-test/mediabench-ii/dist/*",
    "group-pmp-test/mediabench-ii/vendor/mediabench2_video/*",
    "group-pmp-test/fio-bench/dist/*", "*.log", "*.pyc", "*/CVS/*",
    "group-pmp-test/mbedtls-development/docs/architecture/testing/*.md",
)
files = [root / "CMakeLists.txt"]
for part in parts:
    files.extend(p for p in (root / part).rglob("*")
                 if ".git" not in p.parts and "__pycache__" not in p.parts and p.is_file())
# WindowsPath compares case-insensitively. Match the Linux builder's component order.
for path in sorted(files, key=lambda p: p.parts):
    rel = path.relative_to(root).as_posix()
    if any(fnmatchcase(rel, pattern) for pattern in excluded):
        continue
    digest.update(rel.encode() + b"\0")
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1048576), b""):
            h.update(chunk)
    digest.update(h.digest())
print(digest.hexdigest())
