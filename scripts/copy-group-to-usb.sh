#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: $0 /mounted/ext4/usb" >&2; exit 2; }
usb="$(realpath -e -- "$1")"
[[ "$usb" != / && -d "$usb" ]] && mountpoint -q "$usb" &&
  [[ "$(findmnt -rn -o FSTYPE --target "$usb")" == ext4 ]] || {
  echo "Provide the mount root of the ext4 USB partition." >&2
  exit 2
}
dev="$(findmnt -rn -o SOURCE --target "$usb")"
[[ -b "$dev" && "$(lsblk -dnro TYPE "$dev")" == part ]] &&
  lsblk -snro TRAN "$dev" | grep -x 'usb' >/dev/null || {
  echo "Cannot confirm that $dev is a USB partition. No files written." >&2
  exit 2
}
cd "$(dirname "$0")/../artifacts/group-p550"
files=(bootloader_ddr5_secboot.bin ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img eswin-cipher-manifest.txt SHA256SUMS)
for f in "${files[@]}"; do
  [[ -s "$f" && ! -L "$f" ]] || { echo "Missing $f" >&2; exit 3; }
  if [[ -e "$usb/$f" || -L "$usb/$f" ]]; then
    echo "Back up the existing $usb/$f first. No files written." >&2
    exit 3
  fi
done
sha256sum -c SHA256SUMS
printf 'Destination %s mounted at %s\n' "$dev" "$usb"
sudo cp -n -- "${files[@]}" "$usb/"
sync -f "$usb"
cmp SHA256SUMS "$usb/SHA256SUMS"
(cd "$usb" && sha256sum -c SHA256SUMS)
printf 'Expected U-Boot filesize (hex) = %x\n' "$(stat -c %s bootloader_ddr5_secboot.bin)"
