#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${project_dir}"

mapfile -t shell_scripts < <(
  find . -path './.git' -prune -o \
    -path './sources' -prune -o \
    -path './build' -prune -o \
    -path './artifacts' -prune -o \
    -type f -name '*.sh' -print | sort
)

for script in "${shell_scripts[@]}"; do
  bash -n "${script}"
done
echo "PASS: bash syntax (${#shell_scripts[@]} scripts)"

git diff --check
git diff --cached --check
echo "PASS: Git whitespace checks"

unexpected=()
while IFS= read -r -d '' tracked; do
  case "${tracked}" in
    sources/.gitkeep|sources/keystone-group-p550/*) ;;
    sources/*|build/*|downloads/*|sstate-cache/*|release-cache/*|\
    artifacts/*|flash/*|.venv/*|tmp/*)
      unexpected+=("${tracked}")
      ;;
  esac
done < <(git ls-files -z)

if (( ${#unexpected[@]} > 0 )); then
  echo "Generated data or component clones are tracked:" >&2
  printf '  %s\n' "${unexpected[@]}" >&2
  exit 2
fi
echo "PASS: generated directories are not tracked"

git ls-files -z | python3 -c '
import os, subprocess, sys
paths = sys.stdin.buffer.read().split(b"\0")[:-1]
inputs = b"".join(b":" + path + b"\n" for path in paths)
sizes = subprocess.check_output(["git", "cat-file", "--batch-check=%(objectsize)"], input=inputs).splitlines()
if len(paths) != len(sizes):
    sys.exit("Cannot verify staged paths")
for path, size in zip(paths, sizes):
    limit = 8 if path == b"sources/keystone-group-p550/group-pmp-test/sqlite-bench-master/sqlite3.c" else 2
    if int(size) > limit * 1024**2:
        sys.exit("Oversize source file: " + os.fsdecode(path))
'
echo "PASS: source size limits (2 MiB, SQLite amalgamation 8 MiB)"

if [[ -d sources/bitbake/.git && -x .venv/bin/python ]]; then
  ./scripts/verify-sources.sh
elif [[ -d sources/keystone-group-p550/sm ]]; then
  python3 scripts/group-source-id.py
  if [[ -d sources/bitbake/.git ]] && python3 -c 'import yaml' 2>/dev/null; then
    python3 scripts/source-lock.py verify
  else
    echo "SKIP: pin checks need downloaded sources and PyYAML"
  fi
else
  echo "SKIP: source revision check (sources have not been fetched)"
fi

echo "Project checks passed."
