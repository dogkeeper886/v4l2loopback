#!/usr/bin/env bash
# Runs inside a test machine, from kvm/sync-build-test.sh, with v4l2loopback loaded as /dev/video<N>. Streams
# 640x480 YUYV frames through it three ways and checks each by byte count: mmap producer -> mmap reader,
# mmap producer -> read() reader, write() producer -> mmap reader.
#   bash kvm/stream-test.sh [N]     N defaults to 10
# Exit status: 0 when every stream delivered its frames, 1 otherwise.
set -u
D=/dev/video${1:-10}
FRAME=614400  # 640x480 YUYV
T=$(mktemp -d)
fail=0

check() {  # name file frames
  local got want=$(($3 * FRAME))
  got=$(stat -c %s "$2" 2>/dev/null || echo 0)
  if [[ $got == "$want" ]]; then
    echo "== $1: $3 frames, $got bytes"
  else
    echo "== $1 FAILED: $got bytes, want $want"
    fail=1
  fi
}

sudo v4l2-ctl -d "$D" --set-fmt-video-out=width=640,height=480,pixelformat=YUYV || exit 1

# The producers write as fast as they can, so they run until stopped instead of for a frame count. With
# exclusive_caps, the device offers capture only while a producer streams.
sudo timeout 40 v4l2-ctl -d "$D" --stream-out-mmap >/dev/null 2>&1 &
sleep 2
sudo timeout 20 v4l2-ctl -d "$D" --stream-mmap --stream-count=60 --stream-to="$T/mmap.raw"
check "mmap producer -> mmap reader" "$T/mmap.raw" 60
sudo timeout 20 dd if="$D" of="$T/read.raw" bs=$FRAME count=10 status=none
check "mmap producer -> read() reader" "$T/read.raw" 10
sudo pkill -INT -f '[s]tream-out-mmap'
wait

sudo timeout 30 dd if=/dev/zero of="$D" bs=$FRAME count=100000000 status=none &
sleep 2
sudo timeout 20 v4l2-ctl -d "$D" --stream-mmap --stream-count=30 --stream-to="$T/write.raw"
check "write() producer -> mmap reader" "$T/write.raw" 30
sudo pkill -f "[o]f=$D"
wait

sudo rm -rf "$T"
exit $fail
