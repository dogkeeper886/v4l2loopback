#!/usr/bin/env bash
# Copies the working tree of the git repo around the current folder, uncommitted changes included, into a KVM test
# machine and runs make there, so the code compiles against the machine's kernel. The copy replaces ~/<repo name> in
# the machine. The machine file must offer "ssh [CMD]".
#   build.sh kvm/<machine>.sh [make arguments]
set -euo pipefail

machine=$(realpath "${1:?usage: $0 kvm/<machine>.sh [make arguments]}")
shift
cd "$(git rev-parse --show-toplevel)"
dest=$(printf %q "$(basename "$PWD")")

tar -c . | "$machine" ssh "rm -rf ~/$dest && mkdir ~/$dest && tar -x -C ~/$dest"
echo "== Copied $PWD to ~/$dest in the machine"
args=
if (($#)); then args=$(printf '%q ' "$@"); fi
"$machine" ssh "make -C ~/$dest $args"
