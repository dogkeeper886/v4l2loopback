#!/usr/bin/env bash
# A Rocky Linux 10.3 KVM machine for testing v4l2loopback on RHEL 10.3's kernel, which backports Linux 6.18's V4L2
# file-handle changes. Subcommands: up, ssh [CMD], ip, log, log-file, down; see kvm/lib/machine.sh.
NAME=${NAME:-v4l2l-rocky103}
KERNEL=${KERNEL:-6.12.0-264.24.1.el10_3.x86_64}
IMAGE=Rocky-10-GenericCloud-Base-10.3-20261112.0.x86_64.qcow2
IMAGE_URL=https://dl.rockylinux.org/pub/rocky/10/images/x86_64
OSINFO=rocky10
. "$(dirname "$0")/lib/machine.sh"
