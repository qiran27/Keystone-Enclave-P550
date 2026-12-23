#!/usr/bin/env bash
# Native riscv64 or cross-compiled userspace. Only the kernel recipe builds the driver.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
src="$root/sources/keystone-group-p550"
out="$root/artifacts/keystone"
jobs="${JOBS:-4}"
native=OFF
prefix="${CROSS_COMPILE:-riscv64-linux-gnu-}"
deps=(cmake make python3 zstd g++-riscv64-linux-gnu)
if [[ "$(uname -m)" == riscv64 && -z "${CROSS_COMPILE:-}" ]]; then
  prefix=""
  native=ON
  deps=(cmake build-essential python3 zstd libssl-dev)
fi
resume=0
for arg in "$@"; do
  case "$arg" in
    --install-deps) sudo apt-get update; sudo apt-get install -y "${deps[@]}" ;;
    --resume) resume=1 ;;
    *) echo "Usage: $0 [--install-deps] [--resume]" >&2; exit 2 ;;
  esac
done
export CROSS_COMPILE="$prefix" CC="${prefix}gcc" CXX="${prefix}g++" ASM="${prefix}gcc"
[[ "$("$CC" -dumpmachine)" == riscv64* ]] || { echo "Require RV64 GCC" >&2; exit 2; }
id="$(python3 scripts/group-source-id.py)"
work="$root/artifacts/build-group-p550"
stamp="$id $root $prefix $("$CC" -dumpfullversion) $native $(sha256sum scripts/build-keystone-payload-on-board.sh | cut -d' ' -f1)"
if [[ "$resume" != 1 || ! -f "$work/.inputs" || "$(cat "$work/.inputs")" != "$stamp" ]]; then
  rm -rf -- "$work"
fi
mkdir -p "$work" "$out"
printf '%s\n' "$stamp" > "$work/.inputs"
opts=(-DKEYSTONE_SDK_DIR="$work/install" -DKEYSTONE_BITS=64 -DCMAKE_BUILD_TYPE=Release
      -DCMAKE_C_FLAGS="-fno-stack-protector -fno-pie"
      -DCMAKE_CXX_FLAGS="-fno-stack-protector -fno-pie"
      -DCMAKE_EXE_LINKER_FLAGS="-no-pie -Wl,--build-id=none")
cmake -S "$src/sdk" -B "$work/sdk" "${opts[@]}"
cmake --build "$work/sdk" -j "$jobs"
cmake --install "$work/sdk"
cmake -S "$src" -B "$work/app" "${opts[@]}" -DGROUP_PMP_ENABLE_NATIVE_AES_DIAGNOSTIC="$native"
cmake --build "$work/app" -j "$jobs" --target group-pmp-test
bin="$work/app/group-pmp-test"
stage="$(mktemp -d "$work/stage.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
share="$stage/rootfs/usr/share/keystone"
tests="$share/examples/group-pmp-test"
mkdir -p "$tests" "$stage/rootfs/etc/modules-load.d"
cp -a "$work/install" "$share/sdk"
install -m 0755 scripts/validate-keystone-on-board.sh "$tests/"
echo keystone-driver > "$stage/rootfs/etc/modules-load.d/keystone.conf"
install -m 0755 "$bin"/{group-pmp-test-runner,group-pmp-mediabench-board-runner,group-pmp-security-scan,group-pmp-security-capture} "$tests/"
if [[ "$native" == ON ]]; then
  install -m 0755 "$bin"/{aes-native-baseline,crypto-native-baseline} "$tests/"
fi
install -m 0644 "$bin"/*eapp_riscv "$bin"/{.options_log,eyrie-rt,loader.bin} "$tests/"
install -m 0755 "$src"/group-pmp-test/{run-,prepare-}*.sh "$tests/"
sed -i 's/\r$//' "$tests"/*.sh
grep -aqF keystone-group-abi-v20 "$tests/loader.bin"
export LC_ALL=C
for f in "$tests"/{group-pmp-test-runner,eyrie-rt,*.eapp_riscv}; do
  readelf -h "$f" | grep -E 'Machine:.*RISC-V' >/dev/null
done
entry="$(readelf -h "$tests/eyrie-rt" | awk '/Entry point/ {print $NF}')"
first="$(readelf -lW "$tests/eyrie-rt" | awk '$1=="LOAD" && !seen++ {print $3}')"
[[ -n "$entry" && -n "$first" ]] && (( entry == first )) || {
  echo "Bad Eyrie entry or first LOAD address" >&2; exit 4;
}
# The P550 Group SM recognizes one specific transition out of the physical loader.
python3 - "$tests/loader.bin" "$entry" "$src/sm/src/platform/p550/platform.h" <<'PY'
from pathlib import Path
import re
import struct
import sys

loader = Path(sys.argv[1]).read_bytes()
entry = int(sys.argv[2], 0)
expected = re.search(r"^#define P550_EYRIE_ENTRY (0x[0-9a-fA-F]+)UL$", Path(sys.argv[3]).read_text(), re.M)
if not expected or int(expected[1], 16) != entry:
    raise SystemExit("Eyrie entry does not match the P550 Group SM")
pair = struct.pack("<II", 0x18051073, 0x12000073)  # csrw satp,a0 + sfence.vma
pc = loader.find(pair)
if pc < 0 or pc % 2 or loader.count(pair) != 1:
    raise SystemExit("Check the P550 Group SM handoff against loader.S")
print(f"P550 loader handoff at +{pc + 4:#x}, Eyrie entry {entry:#x}")
PY
[[ "$id" == "$(python3 scripts/group-source-id.py)" ]] || { echo "Group sources changed" >&2; exit 4; }
cat > "$stage/PAYLOAD-MANIFEST.txt" <<EOF
board=hifive-premier-p550
kernel=6.12.33-1-premier
keystone_source=keystone-group-p550
keystone_group_sha256=$id
components=sdk,runtime,group-pmp-test
native_diagnostics=$native
driver=in-tree
EOF
cp "$stage/PAYLOAD-MANIFEST.txt" "$share/"
name=keystone-p550-payload.tar.zst
tar --zstd -cf "$stage/../$name" -C "$stage" .
mv -f "$work/$name" "$out/$name"
(cd "$out" && sha256sum "$name" > "$name.sha256")
echo "Group userspace ready: $out/$name"
