# P550 Group 早期调试记录

> 本文记录早期镜像与逐次修补过程。当前 Group 版本已经合并这些修复。请按 [README](../README.md) 下载成套文件和烧录，勿使用下文旧镜像的校验值。

## UART0 复测固件 uartfix.bin

只适用于已经烧录 Group 镜像、已安装修正后主控程序和验收脚本的这台 P550。保留当前 eMMC，重刷原始镜像会丢失板上更新。编译机目录为 `~/keystone-p550-system/artifacts/group-uart-053796f7/`，其中 `usb/uartfix.bin` 的 SHA256 为 `053796f77f446ee8bbe3493a27636ec2ecc56f298a003f8fe464a704ffccbf19`。保留恢复介质及上一版 `hart0.bin`。在 U-Boot 中逐条执行

```text
usb stop
usb reset
ext4ls usb 0:1 /
ext4load usb 0:1 0x90000000 uartfix.bin
echo $filesize
crc32 0x90000000 $filesize
```

仅在本次加载成功、大小为 4187880 字节、`filesize` 为 `3fe6e8`、CRC32 为 `32b1ea85` 时执行 `es_burn write 0x90000000 flash`。保持供电，出现 `bootloader write OK` 后执行 `reset`。直接进入第 4 节。板上原镜像 manifest 不反映后续单独更新的文件。

上次用 `hart0.bin` 测试时，CPU0–3 已对应 hart0–3。修复主控一次申请三个 YXSTM 分片导致的返回值 206 后，三个工作核正常退出且 CPU 全部在线。旧脚本打印 PASS，但借出和归还 CPU1–3 时共记录了六次指向 UART0 地址 `0x50900000` 的总线错误。新版固件仅在冷启动时初始化 UART0，保留各核的 SM 初始化。

### uartfix.bin 实机复测记录

SPI 回读的 3911880 字节启动代码与 `uartfix.bin` 对应段一致。Linux 6.12.33-1-premier 上运行一次第 4 节的主从测试，CPU0–3 与 hart0–3 一一对应，`worker_exits=3`，退出码为 0，CPU 恢复为 `0-3`。本轮 `P550 bus error IRQs: 0 -> 0`，复查未见总线错误、锁死或 RCU 停滞。准备脚本报告 16 个受管或每 CPU 中断无法迁移，本次未验证完全中断隔离或长期稳定性。

本次主控程序 `group-pmp-mw-master-dispatch.eapp_riscv` 的 SHA256 为 `43eb6b66e61f1ac84c5b2e348c87918120c67ce5addc2e147a2eebad5ecce2e5`。日志保存在开发板 `~/p550-uartfix.DrwblW/` 及项目 `artifacts/group-uart-053796f7/p550-uartfix.DrwblW/`。原始镜像未重新打包。

## 历史复测固件 hart0.bin

此版保留 loader 取指异常处理修复，并通过 OpenSBI 的 `cold_boot_allowed` 回调指定 hart0 启动。此前一次启动实际映射为 CPU0–3 对应 hart3、0、1、2，验收脚本在借用 CPU 前停止。请保留脚本的映射检查。

编译机目录为 `~/keystone-p550-system/artifacts/group-hart0-6bf64d52/usb/`，可在该目录执行 `sha256sum -c hart0.sha256`。U 盘中有多份相同长度的固件，使用文件名和 CRC32 区分。备好恢复介质，进入 U-Boot 后逐条执行

```text
usb stop
usb reset
ext4ls usb 0:1 /
ext4load usb 0:1 0x90000000 hart0.bin
echo $filesize
crc32 0x90000000 $filesize
```

仅在加载成功、大小为 4187880 字节、`filesize` 为 `3fe6e8`、CRC32 为 `ed900392` 时执行 `es_burn write 0x90000000 flash`。保持供电，看到 `bootloader write OK` 后执行 `reset`。跳过 eMMC 写入。进入 Ubuntu 后用 `grep -E '^(processor|hart)[[:space:]]*:' /proc/cpuinfo` 检查 CPU0–3 是否一一对应 hart0–3，再按第 4 节验收。仅更新 SPI 时，系统内的 manifest 仍对应原始镜像。

## 历史复测固件 groupfix.bin（仅含 loader 修复）

本节仅适用于已经启动下文原始 Group 镜像、四个成员均在 loader 偏移 `+0xba` 出现 `cause=0xc` 的 P550。原始固件和新固件长度相同。保留原固件和恢复介质，按本节更新 SPI 后直接进入第 4 节。不要执行原始镜像的 eMMC 写入步骤。

编译机上的新固件位于 `~/keystone-p550-system/artifacts/group-loader-fix-4ef9ee3c/usb/`。SHA256 为 `1f7713bde193c515071cdf798d79bc9b1ba195d19993804f41576bea3096753f`。确认 `~/myusb` 已挂载目标 ext4 U 盘第一分区后，在编译机执行

```bash
(
  set -e
  cd ~/keystone-p550-system/artifacts/group-loader-fix-4ef9ee3c/usb
  sha256sum -c groupfix.sha256
  mountpoint -q ~/myusb
  test "$(findmnt -nro FSTYPE -T ~/myusb)" = ext4
  sudo cp -n groupfix.bin ~/myusb/
  sync -f ~/myusb
  cmp groupfix.bin ~/myusb/groupfix.bin
  sudo umount ~/myusb
)
```

在 P550 的 U-Boot 执行

```text
usb stop
usb reset
ext4ls usb 0:1 /
ext4load usb 0:1 0x90000000 groupfix.bin
echo $filesize
crc32 0x90000000 $filesize
```

只有本次加载明确成功、长度为 4187880 字节、`filesize` 为 `3fe6e8`、CRC32 为 `24e5a0df` 时才执行 `es_burn write 0x90000000 flash`。写入时保持供电。看到 `bootloader write OK` 后执行 `reset`。

这次更新只改动 SM，原系统中的两个 manifest 仍记录初次烧录的版本。新启动链记录见编译机 `artifacts/group-loader-fix-4ef9ee3c/bootchain-manifest.txt`。该版本仍需板上验证。完整构建流程见 [构建文档](KEYSTONE-GROUP.md)。

## 原始镜像及固件记录

本次构建产物保存在编译机 192.168.64.131 的 `/home/wuju/keystone-p550-system/artifacts/group-p550/`。内核、Keystone Group、SDK、Runtime、56 个 EApp 和 Linux ESWIN 驱动已装入镜像，启动链含配套的 Group SM。烧录前请备份开发板根文件系统中的程序、密钥、网络配置和数据，保留可恢复的旧版镜像及固件。重新写入 eMMC 会清除原系统，包括原来的 SSH 和静态 IP 配置。

## 1. 编译机核验

以下命令在编译机执行。已有本次产物可直接使用，重新构建命令见 [构建文档](KEYSTONE-GROUP.md)。

```bash
cd ~/keystone-p550-system
cat build-group-validation.log
cd artifacts/group-p550
sha256sum -c SHA256SUMS
printf 'filesize=%x\n' "$(stat -c %s bootloader_ddr5_secboot.bin)"
```

本次镜像大小为 8391609856 字节，bootloader 大小为 4187880 字节。旧版同名固件长度也相同，因此必须校验哈希。下面的 SHA256 只适用于本次构建。

```text
2f4c15f5902828c9cff3bd6f84e36f3418b6e4e8bd7010d2e2a37763d9c2cf5b  ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img
a5a87654de2453207fe08121a843cad10c209054a1e7b48dcfee0c497818df54  bootloader_ddr5_secboot.bin
```

## 2. 在能识别 U 盘的 Ubuntu 主机上操作

如果 U 盘接在编译机上，执行 `cd ~/keystone-p550-system`，跳过下面的远程取件步骤。若用另一台 Ubuntu，先拉取本次构建的四个文件和复制脚本。下面会创建独立目录。

```bash
work=$(mktemp -d "$HOME/p550-group.XXXXXX")
cd "$work"
mkdir -p scripts artifacts/group-p550
src=wuju@192.168.64.131:/home/wuju/keystone-p550-system
scp "$src/scripts/copy-group-to-usb.sh" scripts/
rsync -avS --partial --progress "$src/artifacts/group-p550/" artifacts/group-p550/
(cd artifacts/group-p550 && sha256sum -c SHA256SUMS)
```

把 ext4 U 盘连接到当前 Ubuntu。推荐使用空的 16 GB 或更大 U 盘，第一分区至少留出 9 GB 可用空间。下面首先确认设备名。

```bash
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,LABEL,MODEL,TRAN,RM,MOUNTPOINTS
findmnt -no SOURCE /
```

确认 U 盘第一分区后再执行。示例中的 /dev/sdb1 需要替换成实际设备。若已挂载，跳过 mount 并把 ~/myusb 换为实际挂载点。脚本拒绝覆盖同名文件，若出现冲突先备份旧文件。校验失败不要继续。

```bash
mkdir -p ~/myusb
sudo mount /dev/sdb1 ~/myusb
df -h ~/myusb
bash scripts/copy-group-to-usb.sh ~/myusb
sync
sudo umount ~/myusb
```

## 3. P550 串口进入 U-Boot

插入 U 盘，开机时按键中断自动启动，看到 => 后逐条执行。

```text
usb stop
usb reset
ext4ls usb 0:1 /
mmc list
ext4load usb 0:1 0x90000000 bootloader_ddr5_secboot.bin
echo $filesize
```

只有本次加载成功、字节数为 4187880、filesize 为 3fe6e8，且确认 mmc 0 是要覆盖的 eMMC 时才执行以下写入。切勿在加载失败后写入闪存。

```text
es_burn write 0x90000000 flash
```

看到 bootloader write OK 后执行

```text
es_fs write usb 0 ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img mmc 0
```

等待进度 100% 且明确提示写入 mmc 0 成功，再执行

```text
reset
```

## 4. P550 登录 Ubuntu 后验收

首次启动按串口提示完成登录和初始化。建议保持串口连接。原系统的应用程序和网络设置需要从备份单独恢复。

```bash
uname -r
cat /proc/cmdline
cat /usr/share/keystone/{PAYLOAD-MANIFEST,bootchain-manifest}.txt
ls -l /dev/keystone_enclave /dev/eswin_ipc_misc_dev0
sudo /usr/share/keystone/validate-eswin-cipher-on-board.sh
cd /usr/share/keystone/examples/group-pmp-test
./group-pmp-test-runner --artifact-info
set -o pipefail
sudo ./validate-keystone-on-board.sh 2>&1 | tee ~/p550-group-test.log
echo "test exit=$?"
cat /sys/devices/system/cpu/online
sudo dmesg | grep -iE 'keystone|enclave|lockup|stall|bus error' | tail -80
```

内核应为 6.12.33-1-premier。Group 测试会调整中断和工作队列亲和性，临时借用 CPU1–3。预期测试退出码 0，打印 3W_1HM run ok 和 PASS，CPU 恢复 0-3。出现锁死、总线错误、CPU 未回收时停止测试，保留串口日志。ESWIN 检查仅覆盖设备、模块和库的可用性，实际加速需另做功能测试。

如果无法启动且仍能进入 U-Boot，可用单独备份的已验证配套 bootloader 和镜像回退。若连 U-Boot 都无法进入，则需要板级闪存恢复手段。
