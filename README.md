# Keystone Group for HiFive Premier P550

**Keystone-Group-P550** 分支适用于 SiFive HiFive Premier P550。系统基于 SiFive 2025.11.00-HFP550 的 Ubuntu 24.04 和 Linux `6.12.33-1-premier`，集成 Group SM、SDK、Eyrie Runtime、内核驱动、Group 测试程序和 ESWIN mailbox / cipher 支持。

[下载 Keystone Group v1.0.0](https://github.com/qiran27/Keystone-Enclave-P550/releases/tag/keystone-group-p550-v1.0.0) · [Group 源码](sources/keystone-group-p550/) · [构建与验证](docs/KEYSTONE-GROUP.md)

## 1. 直接使用发布镜像

使用配套的 Group 固件和系统镜像，启动后可直接运行测试，无需在板上编译或安装 payload。请勿混用 main 分支或旧版 Release 的文件。

在 Ubuntu 电脑上新建空目录，安装 `zstd` 和 GitHub CLI。也可以在 Release 页面手动下载全部 22 个附件到同一空目录，跳过 `gh release download`。

```bash
sudo apt-get install -y zstd gh
mkdir ~/p550-group-v1 && cd ~/p550-group-v1
gh release download keystone-group-p550-v1.0.0 --repo qiran27/Keystone-Enclave-P550
```

在下载目录中校验附件并还原镜像。分卷共 18 个，从 `000` 到 `017`。目录需要约 11 GB 可用空间。

```bash
(
  set -euo pipefail
  echo 'b21de20a685e319fe801f03f883e99de329fb21bc61bf56c1b22508a5d050d96  DOWNLOAD-SHA256SUMS' | sha256sum -c -
  sha256sum -c DOWNLOAD-SHA256SUMS
  img=ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img
  test ! -e "$img"
  cat "$img".zst.part-{000..017} | zstd -dc > "$img"
  sha256sum -c SHA256SUMS
)
```

只在全部校验通过后复制文件。准备一个第一分区为 ext4 的 U 盘，建议容量至少 16 GB。用 `lsblk -f` 确认挂载点，以下假设 U 盘已挂载至 `~/myusb`。若有旧文件，请先备份并移走。

```bash
(
  set -eu
  usb="$HOME/myusb"
  mountpoint -q "$usb"
  test "$(findmnt -rn -o FSTYPE -T "$usb")" = ext4
  sha256sum -c SHA256SUMS
  sudo cp -n bootloader_ddr5_secboot.bin ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img eswin-cipher-manifest.txt SHA256SUMS "$usb/"
  sync -f "$usb"
  cmp SHA256SUMS "$usb/SHA256SUMS"
  (cd "$usb" && sha256sum -c SHA256SUMS)
  sudo umount "$usb"
)
```

## 2. 在 P550 上烧录

**以下操作会覆盖 SPI Flash 和 eMMC。** 备份原系统、密钥及用户数据，准备好恢复介质，保持供电。插入 U 盘，通过串口中断自动启动，逐条执行 U-Boot 命令。

```text
usb stop
usb reset
ext4ls usb 0:1 /
mmc list
ext4load usb 0:1 0x90000000 bootloader_ddr5_secboot.bin
echo $filesize
crc32 0x90000000 $filesize
```

确认 `mmc 0` 是目标 eMMC，USB 能列出镜像和固件，且本次加载成功。**仅适用于本次 Release** 的固件长度为 4187880 字节，`filesize` 为 `3fe6e8`，CRC32 为 `32b1ea85`。如任一项不符，停止写入。自行编译的固件应使用本次构建的校验值。

```text
es_burn write 0x90000000 flash
```

看到 `bootloader write OK` 后再写入系统镜像。

```text
es_fs write usb 0 ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img mmc 0
```

等待写入达到 100% 且明确提示成功写入 mmc 0，再执行 `reset`。首次启动按 Ubuntu 提示完成初始化。

## 3. 在 P550 上验证

保留串口连接，在空闲系统上运行。CPU0 负责 Linux 和 Master，CPU1–3 临时交给三个 Worker。验收会设置中断、工作队列和 RCU 亲和性。

```bash
uname -r
grep -E '^(processor|hart)[[:space:]]*:' /proc/cpuinfo
sudo /usr/share/keystone/validate-eswin-cipher-on-board.sh
cd /usr/share/keystone/examples/group-pmp-test
sudo ./validate-keystone-on-board.sh
echo "exit=$?"
cat /sys/devices/system/cpu/online
sudo dmesg | grep -iE 'bus error|lockup|stall|keystone' | tail -60
```

预期输出包含 `3W_1HM run ok`、`worker_exits=3` 和 `PASS`。总线错误计数应保持不变，退出码应为 0，CPU 在线列表应恢复到 `0-3`。如出现总线错误或 CPU 未归还，停止测试并保留本轮日志。

本版固定由 hart0 启动。主控按工作核逐一申请 YXSTM 分片，并在写完所有分片后发布任务。OpenSBI 仅冷启动时初始化 UART0。一次 P550 实机主从测试中三个 Worker 正常退出，总线错误计数为 `0 -> 0`。系统曾报告 16 项 IRQ 亲和性写入被拒，未修改其策略。重新打包后只读核对了 168 个文件，覆盖实测内核、设备树、驱动和 Group 程序。整包尚未重新烧录回归，未进行长期稳定性测试。ESWIN 脚本仅检查设备、模块和库。证明功能使用测试密钥。

## 4. 从源码构建

在 Ubuntu 22.04 x86_64 编译机上以普通用户执行，需可用的 sudo 和 loop 设备。

```bash
git clone --single-branch --branch Keystone-Group-P550 https://github.com/qiran27/Keystone-Enclave-P550.git keystone-p550-system
cd keystone-p550-system
./scripts/install-ubuntu-deps.sh
./fetch-sources.sh
./scripts/verify-sources.sh
set -o pipefail
./scripts/build-keystone-group.sh 2>&1 | tee build-group.log
```

输出目录为 `artifacts/group-p550/`，包含 `bootloader_ddr5_secboot.bin`、`ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img`、`eswin-cipher-manifest.txt` 和 `SHA256SUMS`。在项目目录执行 `./scripts/copy-group-to-usb.sh ~/myusb` 可以复制到已挂载的空白 ext4 U 盘。完成后卸载，再按第 2 节烧录。

修改 `sources/keystone-group-p550/` 下的 `sm`、`sdk`、`runtime`、`linux-keystone-driver` 或 `group-pmp-test` 后，按[构建文档](docs/KEYSTONE-GROUP.md)重新构建。分支包含构建所需源码，省略旧构建目录、历史固件、重复的上游压缩包和可选的 MediaBench 视频数据。源码指纹现在排除这些内容，首次从 Git 构建时会与历史实测包中的旧指纹不同。校验时请使用同一套产物的清单。

## 作者

wuju · [2813480370@qq.com](mailto:2813480370@qq.com)
