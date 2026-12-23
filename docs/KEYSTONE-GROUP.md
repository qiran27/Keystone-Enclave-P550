# Keystone Group 在 HiFive Premier P550 上的构建和验证

## 1. 源码和构建关系

分支 `Keystone-Group-P550` 自带 `sources/keystone-group-p550/`。修改这里的文件后重新运行构建，避免编辑 `build/tmp` 下的临时副本。`fetch-sources.sh` 只获取锁定的外部组件。旧 Release 的固件、内核和 payload 不能与 Group 混用。

| 源码 | 构建目标 |
| --- | --- |
| `sm/src`、`sdk/include/shared` | 在 SiFive 版 OpenSBI 1.6 的 EIC770x 平台链接 Group SM，使用平台目录 `sm/src/platform/p550` |
| `linux-keystone-driver`、`sdk/include/shared` | 与 Linux 6.12.33-1-premier 同树编译模块。补丁 `0003-p550-hsm-cpu-lease.patch` 增加 CPU 借用、启动和事件 IPI |
| `sdk`、`runtime`、`group-pmp-test` | 在编译机交叉编译 SDK、Eyrie、loader、runner 和 EApp。Group 的顶层 `CMakeLists.txt` 提供测试构建入口 |

镜像沿用 SiFive 2025.11.00-HFP550 Ubuntu 24.04 基础系统和 Linux 下的 ESWIN mailbox、es_cipher。旧版内核即使 `uname -r` 相同，也可能缺少借用 CPU 的接口。使用同次构建的 bootloader 和系统镜像。

## 2. Ubuntu 22.04 或 24.04 编译机

获取分支源码，或直接进入已有的完整项目目录。

```bash
git clone --branch Keystone-Group-P550 --single-branch https://github.com/qiran27/Keystone-Enclave-P550.git keystone-p550-system
cd keystone-p550-system
```

在项目根目录以普通用户执行。需要网络、sudo、loop 设备和可挂载 GPT 分区的 Linux 环境。

```bash
chmod +x ./*.sh scripts/*.sh
./scripts/install-ubuntu-deps.sh
./fetch-sources.sh
set -o pipefail
./scripts/build-keystone-group.sh 2>&1 | tee build-group.log
```

构建入口依次生成启动链、用户态包、官方恢复基线，随后构建内核并把模块、设备树和用户态文件装入 Ubuntu 镜像副本，最后挂载校验。构建前请备份已有的 `artifacts/keystone/`、`artifacts/group-p550/` 和 `flash/` 产物。已有最终镜像时，确认备份后用 `./scripts/build-keystone-group.sh --force` 重新生成。仅验证用户态可运行 `./scripts/build-keystone-payload-on-board.sh --resume`，无需开发板。交叉编译默认不打包依赖本机 OpenSSL 的两个 native 对照程序。

脚本比对 Group 源码指纹和 bootloader 校验值。若提示源码不匹配，重新运行完整入口。`flash/` 下的 baseline 只用于恢复。烧录使用 `artifacts/group-p550/` 下的以下文件。

- `bootloader_ddr5_secboot.bin`
- `ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img`

## 3. 把文件复制到 U 盘

在编译机执行以下命令。已有经过校验的镜像时可以直接从这里开始。单独的 payload 不含内核与启动链，无需手动在开发板安装。

```bash
cd ~/keystone-p550-system
sudo ./scripts/validate-eswin-cipher-image.sh
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,LABEL,MODEL,TRAN,RM,MOUNTPOINTS
findmnt -no SOURCE /
```

确认目标是 U 盘的 ext4 第一分区。下面以 /dev/sdb1 为例，按实际输出替换，不能选虚拟机的系统盘。已挂载时直接使用已有挂载点。复制脚本会检查 USB 设备和文件系统，同名文件已存在时会停止。先把旧文件移到备份目录，或使用另一个空的 ext4 U 盘。

```bash
mkdir -p ~/myusb
sudo mount /dev/sdb1 ~/myusb
./scripts/copy-group-to-usb.sh ~/myusb
sync
sudo umount ~/myusb
```

记下脚本打印的十六进制 filesize。确认卸载成功后，把 U 盘插入开发板。

## 4. 烧录和实机验收

在产物目录中运行 `sha256sum -c SHA256SUMS`。全部通过后，把上面两个文件复制到 ext4 U 盘第一分区的根目录，保留一份可恢复的已验证固件和系统。下面两条写入命令分别覆盖 SPI Flash 和目标 eMMC。先备份数据，通过串口进入 U-Boot，逐条检查设备。

```text
usb stop
usb reset
ext4ls usb 0:1 /
mmc list
ext4load usb 0:1 0x90000000 bootloader_ddr5_secboot.bin
echo $filesize
```

确认加载成功、长度与本次固件文件大小一致、目标 eMMC 确实为 `mmc 0` 后再逐条执行。任何一步失败都要停止。

```text
es_burn write 0x90000000 flash
es_fs write usb 0 ubuntu-24.04-preinstalled-server-riscv64-keystone-eswin-cipher.img mmc 0
reset
```

启动 P550 后先检查版本。首次测试保留串口，避免同时运行其他工作负载。

```bash
uname -r
cat /proc/cmdline
cat /usr/share/keystone/{PAYLOAD-MANIFEST,bootchain-manifest}.txt
sudo /usr/share/keystone/validate-eswin-cipher-on-board.sh
cd /usr/share/keystone/examples/group-pmp-test
./group-pmp-test-runner --artifact-info
sudo ./validate-keystone-on-board.sh
cat /sys/devices/system/cpu/online
sudo dmesg | grep -iE 'keystone|enclave|lockup|stall|bus error' | tail -80
```

验收脚本检查内核、驱动、CPU 到 hart 的映射，设置 IRQ、工作队列和 RCU 线程亲和性，执行 `GROUP_PMP_TEST_MODE=p550` 的主从 YXSTM 流水线，再检查 CPU 是否恢复为 `0-3`。新版脚本还会对比测试前后 `/proc/interrupts` 中四个 `bus-error-unit` 的中断总数。预期看到 `3W_1HM run ok`、两次计数相等、脚本输出 `PASS` 且退出码为 0。计数变化时保留本轮内核日志，检查报错时间和物理地址。出现锁死、总线错误或 CPU 未回收都不能算通过。亲和性设置会影响系统调度，重启可清除本次脚本的临时设置。内核引导参数中的隔离配置会随本版内核再次启用。

主控在分发和汇总时按工作核逐个申请、使用、归还 YXSTM 分片。三个工作核仍由掩码 `0xe` 选中。SM 每次只授权一个分片，旧主控一次申请全部三个分片会返回 206。分发阶段完成全部写入和归还后才发布任务，汇总阶段只申请读权限。

## 5. 本版范围

- 默认要求 CPU0–3 分别对应 hart0–3，CPU0 承担 Linux 和主控，CPU1–3 供同组的三个工作成员使用。启动时发现映射不符，验收脚本会在借用前停止。
- PMP 0 保护 SM，1–3 保留平台地址空洞。Linux 视图中 4 保护 ACLINT、5 拒绝访问 YXSTM。飞地视图中 4–5 用作 YXSTM 的 TOR 窗口。6 保护按 NAPOT 对齐的 Group EPM 池，7 在宿主和成员私有 UTM 之间切换。
- 同时只支持一个驻留 EPM 池。多组并驻、共享 UTM 和 VisionFive2 的 JH7110 SEC 直通请求会被拒绝。组内仍可使用 YXSTM。ESWIN 加速器由 Linux 驱动管理。
- 证明使用测试密钥。构建成功、QEMU 用户态启动以及静态镜像检查均不能替代真实设备的隔离、计时、中断和 CPU 回收测试。其他工作负载需要分别验证。
