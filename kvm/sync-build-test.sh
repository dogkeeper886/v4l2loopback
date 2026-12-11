#!/usr/bin/env bash
# Tests this repo's working tree, uncommitted changes included, in the Rocky 9.9 VM of kvm/rocky-9.9.sh: copies it
# in, builds v4l2loopback against the VM's running kernel, loads it, runs the ioctls that oopsed RHEL 9.9 hosts
# (v4l2-ctl --all and --list-formats), and unloads it. Never build or load v4l2loopback on the host itself.
#   kvm/sync-build-test.sh     needs the VM: kvm/rocky-9.9.sh up
# Exit status: 0 passed, 1 build failed, 2 test failed, 3 the VM crashed (its oops is printed from the serial log),
# 4 the VM is not reachable.
set -euo pipefail

cd "$(dirname "$0")/.."
VM=kvm/rocky-9.9.sh
NAME=${NAME:-v4l2l-rocky99}
SERIAL_LOG=/var/log/libvirt/qemu/$NAME-serial.log
DEST=v4l2loopback  # in the VM user's home
DEVICE_NR=10
SSH="ssh -q -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

ip=$($VM ip)
if [[ -z $ip ]] || ! $VM ssh true; then
  echo "$NAME is not reachable; start it with: $VM up" >&2
  exit 4
fi

rsync -a --delete -e "$SSH" ./ "$USER@$ip:$DEST/"
echo "== Copied $(git describe --always --dirty 2>/dev/null || echo 'the working tree') to $NAME ($ip)"

kernel=$($VM ssh uname -r)
echo "== Building v4l2loopback.ko for $kernel"
if ! $VM ssh make -C "$DEST" v4l2loopback.ko; then
  echo "== BUILD FAILED on $kernel"
  exit 1
fi
# Flush the build to disk: a crash loses unflushed files, and faddr2line needs this v4l2loopback.ko afterwards.
$VM ssh sync

# A crash cuts the connection; the boot id and the serial log's size before the test tell a crash from a failure.
boot_id=$($VM ssh cat /proc/sys/kernel/random/boot_id)
log_start=$(sudo stat -c %s "$SERIAL_LOG")
echo "== Testing: load, v4l2-ctl --all and --list-formats on /dev/video$DEVICE_NR, unload"
set +e
$VM ssh bash -s <<EOF
sudo rmmod v4l2loopback 2>/dev/null
sudo dmesg -C
set -x
# insmod loads no dependencies, and a VM without a camera has not loaded videodev.
for dep in \$(modinfo -F depends $DEST/v4l2loopback.ko | tr , ' '); do sudo modprobe \$dep; done
sudo insmod $DEST/v4l2loopback.ko video_nr=$DEVICE_NR card_label=CleanCam exclusive_caps=1 &&
  sudo v4l2-ctl -d /dev/video$DEVICE_NR --all &&
  sudo v4l2-ctl -d /dev/video$DEVICE_NR --list-formats &&
  sudo rmmod v4l2loopback
status=\$?
set +x
echo "== Kernel messages"
sudo dmesg
sudo rmmod v4l2loopback 2>/dev/null
exit \$status
EOF
status=$?
set -e

if ((status == 255)); then
  echo "== Lost the connection; waiting for $NAME to come back"
  deadline=$((SECONDS + 300))
  until new_boot_id=$($VM ssh cat /proc/sys/kernel/random/boot_id 2>/dev/null); do
    if ((SECONDS > deadline)); then
      echo "== $NAME did not come back within 5 minutes; see: $VM log" >&2
      exit 3
    fi
    sleep 5
  done
  if [[ $new_boot_id != "$boot_id" ]]; then
    echo "== THE VM CRASHED during the test. Serial log since the test started:"
    sudo tail -c +$((log_start + 1)) "$SERIAL_LOG" | tr -d '\r' |
      grep -E -A 40 'BUG:|Oops|general protection|Kernel panic|RIP:' | head -80
    exit 3
  fi
  echo "== The connection dropped but $NAME did not reboot" >&2
  exit 2
fi
if ((status != 0)); then
  echo "== TEST FAILED (exit $status)"
  exit 2
fi
echo "== PASSED on $kernel"
