#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
artifact_dir="${project_dir}/artifacts/keystone"
deploy_dir="${project_dir}/build/tmp/deploy/images/hifive-premier-p550"
cd "${project_dir}"
./scripts/verify-sources.sh
group_id="$(python3 scripts/group-source-id.py)"
./scripts/kas-build.sh build
[[ "$group_id" == "$(python3 scripts/group-source-id.py)" ]] || {
  echo "Group source changed during build" >&2
  exit 3
}

bootloader="${deploy_dir}/bootloader_ddr5_secboot.bin"
sm_reference="${deploy_dir}/fw_payload.bin"
sm_elf="${deploy_dir}/fw_payload.elf"
for f in "$bootloader" "$sm_reference" "$sm_elf"; do
  [[ -s "$f" ]] || { echo "Missing $f" >&2; exit 4; }
done
symbols="$(nm -n "$sm_elf")"
symbol() {
  awk -v key="$1" '$3 == key { print "0x" $1; found=1 } END { exit !found }' <<<"$symbols"
}
fw_start="$(symbol _fw_start)"
fw_rw_start="$(symbol _fw_rw_start)"
fw_end="$(symbol _fw_end)"
# Four 16 KiB stacks and the EIC770x OpenSBI heap precede U-Boot.
sm_measurement_size=$((fw_rw_start - fw_start))
if (( fw_start != 0x80000000 || sm_measurement_size <= 0 ||
      fw_rw_start >= fw_end || fw_end + 0x1c000 > 0x80200000 ||
      $(stat -c '%s' "$sm_reference") < sm_measurement_size )); then
  echo "Unexpected P550 firmware layout: $fw_start $fw_rw_start $fw_end" >&2
  exit 4
fi
symbol group_run_hart >/dev/null || { echo "Missing Group SM in fw_payload.elf" >&2; exit 5; }
# The HFP550 nsign.cfg packs a plaintext payload. An old bootchain deploy
# cache can otherwise silently pair a previous SM with the new manifest.
python3 - "$bootloader" "$sm_reference" "$sm_elf" <<'PY'
from pathlib import Path
import struct
import sys

boot, payload, elf = (Path(p).read_bytes() for p in sys.argv[1:])
if payload not in boot:
    raise SystemExit("Bootloader does not contain the deployed fw_payload.bin")
if elf[:6] != b"\x7fELF\x02\x01":
    raise SystemExit("Expected an ELF64 little-endian OpenSBI image")
phoff, = struct.unpack_from("<Q", elf, 32)
stride, count = struct.unpack_from("<HH", elf, 54)
checked = 0
for i in range(count):
    kind, flags, offset, _, addr, size = struct.unpack_from("<IIQQQQ", elf, phoff + stride * i)
    if kind != 1 or not size:
        continue
    start = addr - 0x80000000
    if start < 0 or payload[start:start+size] != elf[offset:offset+size]:
        raise SystemExit("OpenSBI ELF and deployed firmware differ")
    checked += bool(flags & 1)
if not checked:
    raise SystemExit("No executable OpenSBI segment found")
print("Verified Group ELF, firmware and packaged bootloader")
PY
sm_evidence="$sm_elf"

mkdir -p "${artifact_dir}"
install -m 0644 "${bootloader}" \
  "${artifact_dir}/bootloader_ddr5_secboot.bin"
install -m 0644 "${sm_reference}" \
  "${artifact_dir}/fw_payload.bin"

cat > "${artifact_dir}/bootchain-manifest.txt" <<EOF
artifact=bootloader_ddr5_secboot.bin
board=hifive-premier-p550
release_base=2025.11.00-HFP550
keystone_source=keystone-group-p550
keystone_group_sha256=$group_id
security_monitor=enabled
attestation=test-only-no-device-root-key
attestation_sm_reference=fw_payload.bin
attestation_sm_reference_size=${sm_measurement_size}
attestation_sm_reference_sha256=$(sha256sum "${artifact_dir}/fw_payload.bin" | awk '{print $1}')
validation=hardware-required
sm_build_evidence=$(basename "${sm_evidence}")
sm_build_evidence_sha256=$(sha256sum "${sm_evidence}" | awk '{print $1}')
sha256=$(sha256sum "${artifact_dir}/bootloader_ddr5_secboot.bin" | awk '{print $1}')
EOF

echo "Keystone test bootchain: ${artifact_dir}/bootloader_ddr5_secboot.bin"
echo "Manifest: ${artifact_dir}/bootchain-manifest.txt"
echo "This artifact still requires the hardware gates in docs/KEYSTONE-GROUP.md."
