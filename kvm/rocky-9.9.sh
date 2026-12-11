#!/usr/bin/env bash
# A Rocky Linux 9.9 KVM machine for testing v4l2loopback on RHEL 9.9's kernel, which backports Linux 6.18's V4L2
# file-handle changes. Subcommands: up, ssh [CMD], ip, log, log-file, down; see kvm/lib/machine.sh.
NAME=${NAME:-v4l2l-rocky99}
KERNEL=${KERNEL:-5.14.0-741.33.1.el9_9.x86_64}
IMAGE=Rocky-9-GenericCloud-Base-9.9-20261112.0.x86_64.qcow2
IMAGE_URL=https://dl.rockylinux.org/pub/rocky/9/images/x86_64
OSINFO=rocky9
. "$(dirname "$0")/lib/machine.sh"
