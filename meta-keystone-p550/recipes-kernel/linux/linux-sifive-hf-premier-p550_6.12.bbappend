FILESEXTRAPATHS:prepend := "${THISDIR}/files:${THISDIR}/../../../sources/keystone-group-p550:"
# The exact kernel revision is pinned by meta-sifive and sources.lock.yml.
# Avoid requiring an SSH credential or a local branch ref for that immutable
# commit; fetch-sources.sh deliberately checks out locked commits detached.
SRC_URI:prepend = "git://github.com/sifive/riscv-linux.git;protocol=https;name=machine;nobranch=1 "

# Port 9418 used by the native Git protocol is commonly blocked. The locked
# kernel metadata commit is also cached locally, with HTTPS as the fallback.
SRC_URI:append = " git://git.yoctoproject.org/yocto-kernel-cache;protocol=https;type=kmeta;name=meta;nobranch=1;destsuffix=${KMETA}"

SRC_URI:append = " \
    file://0001-eswin-cipher-backport-for-p550.patch \
    file://0002-keystone-driver-in-tree.patch \
    file://eswin-cipher.cfg \
    file://eswin-cipher/Kconfig \
    file://eswin-cipher/Makefile \
    file://eswin-cipher/eswin-ipc-scpu.c \
    file://eswin-cipher/eswin-ipc-scpu.h \
    file://eswin-cipher/eswin-mailbox.c \
    file://eswin-cipher/eswin-mailbox.h \
    file://eswin-cipher/eswin-mailbox-dt.h \
    file://keystone-driver/Kconfig \
    file://keystone-driver/Makefile \
    file://0003-p550-hsm-cpu-lease.patch \
    file://linux-keystone-driver \
    file://sdk \
"

SRCREV_FORMAT = "meta_machine"
# The local Group tree removes the old Git suffix from PKGV. Bump only
# the package epoch so upgrades from the VF2-based feed stay monotonic.
PKGE = "1"

SRC_URI:remove = " \
    git://git@github.com/sifive/riscv-linux.git;protocol=ssh;name=machine;branch=${KBRANCH} \
    git://git.yoctoproject.org/yocto-kernel-cache;type=kmeta;name=meta;branch=yocto-6.12;destsuffix=${KMETA} \
"

KERNEL_MODULE_AUTOLOAD += "eswin-mailbox es_cipher keystone-driver"
KERNEL_LOCALVERSION = "-1-premier"

do_patch:append() {
    install -d ${S}/drivers/crypto/eswin
    install -d ${S}/include/linux/mailbox
    install -d ${S}/include/dt-bindings/mailbox
    install -d ${S}/include/uapi/linux

    install -m 0644 ${UNPACKDIR}/eswin-cipher/Kconfig \
        ${S}/drivers/crypto/eswin/Kconfig
    install -m 0644 ${UNPACKDIR}/eswin-cipher/Makefile \
        ${S}/drivers/crypto/eswin/Makefile
    install -m 0644 ${UNPACKDIR}/eswin-cipher/eswin-ipc-scpu.c \
        ${S}/drivers/crypto/eswin/eswin-ipc-scpu.c
    install -m 0644 ${UNPACKDIR}/eswin-cipher/eswin-ipc-scpu.h \
        ${S}/include/uapi/linux/eswin-ipc-scpu.h
    install -m 0644 ${UNPACKDIR}/eswin-cipher/eswin-mailbox.c \
        ${S}/drivers/mailbox/eswin-mailbox.c
    install -m 0644 ${UNPACKDIR}/eswin-cipher/eswin-mailbox.h \
        ${S}/include/linux/mailbox/eswin-mailbox.h
    install -m 0644 ${UNPACKDIR}/eswin-cipher/eswin-mailbox-dt.h \
        ${S}/include/dt-bindings/mailbox/eswin-mailbox.h

    install -d ${S}/drivers/misc/keystone/shared
    install -m 0644 ${UNPACKDIR}/linux-keystone-driver/*.[ch] \
        ${UNPACKDIR}/keystone-driver/Kconfig ${UNPACKDIR}/keystone-driver/Makefile \
        ${S}/drivers/misc/keystone/
    install -m 0644 ${UNPACKDIR}/sdk/include/shared/*.h \
        ${S}/drivers/misc/keystone/shared/
}
