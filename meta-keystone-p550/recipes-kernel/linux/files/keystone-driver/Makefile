# SPDX-License-Identifier: GPL-2.0

obj-$(CONFIG_KEYSTONE_DRIVER) += keystone-driver.o
ccflags-y += -I$(src)/shared
keystone-driver-y := keystone-group.o keystone-lease-dvfs.o keystone-lease-idle.o keystone-path-trace.o \
	keystone.o \
	keystone-page.o \
	keystone-ioctl.o \
	keystone-enclave.o \
	keystone-sbi.o
