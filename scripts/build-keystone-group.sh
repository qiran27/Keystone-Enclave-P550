#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$*" in
  ""|--force) ;;
  *) echo "Usage: $0 [--force]" >&2; exit 2 ;;
esac
out=artifacts/group-p550
image=$out/ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img
if [[ -e "$image" && "${1:-}" != --force ]]; then
  echo "Existing image: $image. Back it up before using --force." >&2
  exit 2
fi
./scripts/build-keystone-bootchain.sh
./scripts/build-keystone-payload-on-board.sh --resume
baseline=flash/hifive-premier-p550-2025.11.00-HFP550-baseline
if [[ ! -s "$baseline/SHA256SUMS" ]] || ! (cd "$baseline" && sha256sum -c SHA256SUMS); then
  ./prepare-flash-assets.sh --baseline
fi
./scripts/build-eswin-cipher-image.sh --output-dir "$out" "$@"
sudo ./scripts/validate-eswin-cipher-image.sh "$image"
