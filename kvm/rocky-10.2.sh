#!/usr/bin/env bash
# A Rocky Linux 10.2 KVM machine for testing v4l2loopback on RHEL 10.2's kernel, which backports Linux 6.18's V4L2
# file-handle changes. Subcommands: up, ssh [CMD], ip, log, log-file, down; see kvm/lib/machine.sh.
NAME=${NAME:-v4l2l-rocky102}
KERNEL=${KERNEL:-6.12.0-211.74.1.el10_2.x86_64}
IMAGE=Rocky-10-GenericCloud-Base-10.2-20260525.0.x86_64.qcow2
IMAGE_URL=https://dl.rockylinux.org/vault/rocky/10.2/images/x86_64
OSINFO=rocky10
# The image's repos point at the current Rocky 10 release; the archive keeps the packages and kernel at 10.2.
PRE_INSTALL=$(cat <<'EOF'
#!/bin/sh
set -e
sed -i -e 's|^mirrorlist=|#mirrorlist=|' \
  -e 's|^#baseurl=http://dl.rockylinux.org/$contentdir/$releasever/|baseurl=https://dl.rockylinux.org/vault/rocky/10.2/|' \
  /etc/yum.repos.d/rocky*.repo
dnf clean all
EOF
)
. "$(dirname "$0")/lib/machine.sh"
