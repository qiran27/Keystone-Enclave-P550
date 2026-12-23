#!/usr/bin/env bash
set -eu
echo "Legacy fetch disabled. Checking the locally supplied Keystone Group tree." >&2
exec python3 "$(dirname "$0")/group-source-id.py"
