#!/usr/bin/env bash
set -euo pipefail
if [[ "$(uname -m)" != riscv64 || "$(uname -r)" != 6.12.33-1-premier ]]; then
  echo "Run on a P550 booted with the Group kernel and OpenSBI." >&2
  exit 2
fi
if (( EUID != 0 )); then exec sudo bash "$0" "$@"; fi
cd /usr/share/keystone/examples/group-pmp-test
modprobe keystone-driver
[[ -c /dev/keystone_enclave && "$(cat /sys/module/keystone_driver/version)" == 1.0.0-group-pmp-v6 ]]
grep -qx CONFIG_RISCV_HSM_CPU_LEASE=y "/boot/config-$(uname -r)"
python3 - <<'CHECK_MAP'
from pathlib import Path
for i in range(4):
    reg = Path(f"/sys/devices/system/cpu/cpu{i}/of_node/reg")
    hart = int.from_bytes(reg.read_bytes(), "big")
    if hart != i:
        raise SystemExit(f"CPU{i} maps to hart{hart}. Aborting before CPU lease.")
CHECK_MAP
bus_error_count() {
  # Each P550 hart has a BEU. Linux may route all four IRQs to CPU0.
  awk '$NF ~ /[.]bus-error-unit$/ && $2 ~ /^[0-9]+$/ {
         ++n
         for (i=2; i<=NF && $i ~ /^[0-9]+$/; i++) total += $i
       }
       END { if (n != 4) exit 1; printf "%.0f\n", total }' /proc/interrupts
}
./group-pmp-test-runner --artifact-info
before=$(bus_error_count) || { echo "Cannot read all four P550 bus error counters" >&2; exit 4; }
./prepare-3w1hm-isolation.sh apply
rc=0
GROUP_PMP_TEST_MODE=p550 taskset -c 0 ./group-pmp-test-runner || rc=$?
[[ "$(cat /sys/devices/system/cpu/online)" == 0-3 ]] || { echo "Workers did not return online" >&2; exit 3; }
after=$(bus_error_count) || { echo "Cannot recheck all four P550 bus error counters" >&2; exit 4; }
echo "P550 bus error IRQs: $before -> $after"
if (( after != before )); then
  echo "Bus error counters changed during validation. Check dmesg before retrying." >&2
  if (( rc == 0 )); then rc=4; fi
fi
if (( rc != 0 )); then exit "$rc"; fi
echo "PASS: P550 Group master + 3 workers, YXSTM pipeline, Linux CPUs online"
