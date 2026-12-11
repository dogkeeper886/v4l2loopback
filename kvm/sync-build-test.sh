#!/usr/bin/env bash
# Tests this repo's working tree, uncommitted changes included, in a KVM test machine the way a user installs
# v4l2loopback: copies the tree in, builds the module against the machine's kernel, installs it with make install and
# depmod, loads it by name with modprobe, runs v4l2-ctl and kvm/stream-test.sh on /dev/video10, and unloads it.
# Never build or load v4l2loopback on the host itself.
#   kvm/sync-build-test.sh kvm/<machine>.sh     needs the machine running: kvm/<machine>.sh up
# Exit status: 0 passed, 1 the build failed or warned or the install failed, 2 a test failed or the kernel logged a
# problem, 3 the VM crashed (its oops is printed from the serial log), 4 the VM is not reachable.
set -euo pipefail

machine=$(realpath "${1:?usage: $0 kvm/<machine>.sh}")
cd "$(dirname "$0")/.."
vm=$(basename "$machine" .sh)
DEST=v4l2loopback  # in the VM user's home
DEVICE_NR=10
SSH="ssh -q -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

ip=$("$machine" ip)
if [[ -z $ip ]] || ! "$machine" ssh true; then
  echo "$vm is not reachable; start it with: $machine up" >&2
  exit 4
fi
serial_log=$("$machine" log-file)

rsync -a --delete -e "$SSH" ./ "$USER@$ip:$DEST/"
echo "== Copied $(git describe --always --dirty 2>/dev/null || echo 'the working tree') to $vm ($ip)"

kernel=$("$machine" ssh uname -r)
echo "== Building v4l2loopback.ko for $kernel"
build_log=$(mktemp)
trap 'rm -f "$build_log"' EXIT
if ! "$machine" ssh make -C "$DEST" v4l2loopback.ko 2>&1 | tee "$build_log"; then
  echo "== BUILD FAILED on $kernel"
  exit 1
fi
warnings=$(grep -c -i 'warning:' "$build_log" || true)
if ((warnings > 0)); then
  echo "== BUILD WARNED $warnings times on $kernel"
  exit 1
fi

echo "== Installing: make install, depmod"
if ! "$machine" ssh "sudo make -C $DEST install >/tmp/install.log 2>&1 || { cat /tmp/install.log; exit 1; }
  sudo depmod -a && echo \"installed as \$(modinfo -n v4l2loopback)\""; then
  echo "== INSTALL FAILED on $kernel"
  exit 1
fi
# Flush to disk: a crash loses unflushed files, and faddr2line needs this build's v4l2loopback.ko afterwards.
"$machine" ssh sync

# A crash cuts the connection; the boot id and the serial log's size before the test tell a crash from a failure.
boot_id=$("$machine" ssh cat /proc/sys/kernel/random/boot_id)
log_start=$(sudo stat -c %s "$serial_log")
echo "== Testing: modprobe, v4l2-ctl --all and --list-formats on /dev/video$DEVICE_NR, kvm/stream-test.sh, modprobe -r"
set +e
"$machine" ssh bash -s <<EOF
sudo modprobe -r v4l2loopback 2>/dev/null
sudo dmesg -C
set -x
sudo modprobe v4l2loopback video_nr=$DEVICE_NR card_label=CleanCam exclusive_caps=1 &&
  sudo v4l2-ctl -d /dev/video$DEVICE_NR --all &&
  sudo v4l2-ctl -d /dev/video$DEVICE_NR --list-formats &&
  bash $DEST/kvm/stream-test.sh $DEVICE_NR &&
  sudo modprobe -r v4l2loopback
status=\$?
set +x
echo "== Kernel messages"
sudo dmesg
if sudo dmesg | grep -q -E 'BUG:|WARNING:|Oops|Call Trace'; then
  echo "== The kernel logged a problem"
  status=2
fi
sudo modprobe -r v4l2loopback 2>/dev/null
exit \$status
EOF
status=$?
set -e

if ((status == 255)); then
  echo "== Lost the connection; waiting for $vm to come back"
  deadline=$((SECONDS + 300))
  until new_boot_id=$("$machine" ssh cat /proc/sys/kernel/random/boot_id 2>/dev/null); do
    if ((SECONDS > deadline)); then
      echo "== $vm did not come back within 5 minutes; see: $machine log" >&2
      exit 3
    fi
    sleep 5
  done
  if [[ $new_boot_id != "$boot_id" ]]; then
    echo "== THE VM CRASHED during the test. Serial log since the test started:"
    sudo tail -c +$((log_start + 1)) "$serial_log" | tr -d '\r' |
      grep -E -A 40 'BUG:|Oops|general protection|Kernel panic|RIP:' | head -80
    exit 3
  fi
  echo "== The connection dropped but $vm did not reboot" >&2
  exit 2
fi
if ((status != 0)); then
  echo "== TEST FAILED (exit $status)"
  exit 2
fi
echo "== PASSED on $kernel"
