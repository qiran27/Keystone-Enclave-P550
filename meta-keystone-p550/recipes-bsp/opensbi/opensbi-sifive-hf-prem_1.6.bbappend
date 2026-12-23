FILESEXTRAPATHS:prepend := "${THISDIR}/files:${THISDIR}/../../../sources/keystone-group-p550:"

# The exact OpenSBI revision is pinned by meta-sifive and sources.lock.yml.
# The switch to local Group sources drops the old Keystone Git suffix.
PKGE = "1"
SRC_URI:remove = "git://github.com/riscv/opensbi.git;branch=master;protocol=https"
SRC_URI:prepend = "git://github.com/riscv/opensbi.git;protocol=https;nobranch=1 "

# Directory inputs participate in BitBake task checksums, including uncommitted edits.
SRC_URI:append = " \
    file://sm \
    file://sdk \
    file://0001-eswin-eic770x-integrate-keystone-sm.patch \
    file://0013-opensbi-p550-hand-pmp-back-to-keystone.patch \
    file://0019-keystone-p550-use-opensbi-trap-entry.patch \
    file://0022-keystone-p550-skip-opensbi-locked-pmp-layout.patch \
    file://0023-p550-group-boot-hart0.patch \
    file://0024-p550-initialize-uart0-only-on-cold-boot.patch \
"

KEYSTONE_COPY = "${S}/keystone-sm"
KEYSTONE_SDK_COPY = "${S}/keystone-sdk"

do_keystone_prepare() {
    rm -rf ${KEYSTONE_COPY} ${KEYSTONE_SDK_COPY}
    cp -a ${UNPACKDIR}/sm ${KEYSTONE_COPY}
    cp -a ${UNPACKDIR}/sdk ${KEYSTONE_SDK_COPY}
    sed '/^#warning Using TEST device root key/d' \
        ${KEYSTONE_SDK_COPY}/include/verifier/test_dev_key.h \
        > ${KEYSTONE_COPY}/src/platform/p550/test_dev_key.h
}

addtask keystone_prepare after do_patch before do_configure

EXTRA_OEMAKE:append = " \
    KEYSTONE_SM=${KEYSTONE_COPY} \
    KEYSTONE_SDK_DIR=${KEYSTONE_SDK_COPY} \
"
