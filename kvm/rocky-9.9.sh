#!/usr/bin/env bash
# A Rocky Linux 9.9 KVM machine for testing v4l2loopback on RHEL 9.9 kernels (5.14.0-741.x), which backport
# Linux 6.18's V4L2 file-handle rework. An oops takes down this VM instead of the host and lands in the serial log;
# the guest's kdump saves a vmcore in its /var/crash and reboots it, within seconds.
#   kvm/rocky-9.9.sh up        create the VM when missing (downloading the cloud image once), start it when shut off,
#                              and wait until it runs $KERNEL
#   kvm/rocky-9.9.sh ssh [CMD] log in, or run CMD
#   kvm/rocky-9.9.sh ip        print the VM's address
#   kvm/rocky-9.9.sh log       follow the serial log: kernel messages and oopses, across reboots
#   kvm/rocky-9.9.sh down      delete the VM and its disk; keeps the downloaded image and the serial log
set -euo pipefail

NAME=${NAME:-v4l2l-rocky99}
KERNEL=${KERNEL:-5.14.0-741.33.1.el9_9.x86_64}  # the kernel under test, with its kernel-devel
IMAGE=Rocky-9-GenericCloud-Base-9.9-20261112.0.x86_64.qcow2
IMAGE_URL=https://dl.rockylinux.org/pub/rocky/9/images/x86_64
SSH_KEY=${SSH_KEY:-$HOME/.ssh/id_ed25519.pub}
IMAGES=/var/lib/libvirt/images
DISK=$IMAGES/$NAME.qcow2
SEED=$IMAGES/$NAME-seed.iso
SERIAL_LOG=/var/log/libvirt/qemu/$NAME-serial.log
export LIBVIRT_DEFAULT_URI=qemu:///system

ip() { virsh domifaddr "$NAME" 2>/dev/null | awk '/ipv4/ {sub(/\/.*/, "", $4); print $4; exit}'; }

# The VM gets a new host key at each "up", so known_hosts would only collect stale entries. The keepalive ends the
# connection about 15 s after the VM crashes, which otherwise leaves ssh waiting forever.
guest() {
  ssh -q -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$USER@$(ip)" "$@"
}

user_data() {
  cat <<EOF
#cloud-config
hostname: $NAME
users:
  - name: $USER
    groups: wheel
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - $(cat "$SSH_KEY")
ssh_pwauth: false
write_files:
  - path: /etc/sysctl.d/90-oops.conf
    content: |
      # Panic on an oops, as the host does; kdump then reboots the VM, or, if kdump failed, the kernel 10 s later.
      kernel.panic_on_oops = 1
      kernel.panic = 10
runcmd:
  # The packages of kvm/packages.txt; v4l-utils comes from CRB.
  - dnf -y --enablerepo=crb install kernel-$KERNEL kernel-devel-$KERNEL gcc make elfutils-libelf-devel rsync v4l-utils
  - grubby --set-default /boot/vmlinuz-$KERNEL
  - grubby --update-kernel=ALL --args=console=ttyS0,115200n8
power_state:
  mode: reboot
  message: rebooting into $KERNEL
EOF
}

create() {
  if ! sudo test -e "$IMAGES/$IMAGE"; then
    local tmp
    tmp=$(mktemp -d)
    curl -fL --progress-bar -o "$tmp/$IMAGE" "$IMAGE_URL/$IMAGE"
    curl -fsS "$IMAGE_URL/CHECKSUM" | grep -F "($IMAGE)" | (cd "$tmp" && sha256sum -c -)
    sudo install -m 644 "$tmp/$IMAGE" "$IMAGES/$IMAGE"
    rm -rf "$tmp"
  fi
  sudo qemu-img create -q -f qcow2 -F qcow2 -b "$IMAGES/$IMAGE" "$DISK" 20G

  local seed_dir
  seed_dir=$(mktemp -d)
  user_data >"$seed_dir/user-data"
  printf 'instance-id: %s\nlocal-hostname: %s\n' "$NAME" "$NAME" >"$seed_dir/meta-data"
  genisoimage -quiet -output "$seed_dir/seed.iso" -volid cidata -joliet -rock "$seed_dir/user-data" "$seed_dir/meta-data"
  sudo install -m 644 "$seed_dir/seed.iso" "$SEED"
  rm -rf "$seed_dir"

  virt-install --name "$NAME" --osinfo rocky9 --memory 4096 --vcpus 4 --cpu host-passthrough --import \
    --disk "path=$DISK,bus=virtio" --disk "path=$SEED,device=cdrom" \
    --network network=default,model=virtio --graphics none \
    --serial "pty,log.file=$SERIAL_LOG,log.append=on" --noautoconsole
}

up() {
  if ! virsh dominfo "$NAME" >/dev/null 2>&1; then
    create
  else
    local state
    state=$(virsh domstate "$NAME")
    case $state in
      running) ;;
      "shut off") virsh start "$NAME" >/dev/null ;;  # as after a host reboot
      *) echo "$NAME is $state; run: $0 down" >&2; exit 1 ;;
    esac
  fi

  # cloud-init installs the kernel and reboots into it; the VM is ready once it runs $KERNEL and cloud-init is done.
  echo "Waiting for $NAME to boot into $KERNEL (several minutes)..."
  local deadline=$((SECONDS + 1200))
  until [[ $(guest uname -r 2>/dev/null) == "$KERNEL" ]] && guest cloud-init status --wait >/dev/null 2>&1; do
    if ((SECONDS > deadline)); then
      echo "$NAME is not ready after 20 minutes; see: $0 log" >&2
      exit 1
    fi
    sleep 10
  done
  echo "$NAME is ready at $(ip), running $KERNEL."
}

down() {
  virsh destroy "$NAME" >/dev/null 2>&1 || true
  virsh undefine "$NAME" >/dev/null 2>&1 || true
  sudo rm -f "$DISK" "$SEED"
  echo "Deleted $NAME. Kept $IMAGES/$IMAGE and $SERIAL_LOG."
}

case ${1:-} in
  up) up ;;
  ssh) shift; guest "$@" ;;
  ip) ip ;;
  log) sudo tail -n +1 -F "$SERIAL_LOG" ;;
  down) down ;;
  *) echo "usage: $0 up|ssh [CMD]|ip|log|down" >&2; exit 2 ;;
esac
