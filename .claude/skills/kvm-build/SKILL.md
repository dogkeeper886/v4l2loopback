---
description: >-
  An agent compiles this repo's code in a KVM test machine by its own ideas.
  The code changes on the host, but it has to compile against the machine's
  kernel, not the host's. A copy made by hand drops uncommitted changes or
  keeps stale files, and a build on the host compiles against the wrong
  kernel. This skill asks the agent to copy the working tree and compile it in
  the machine with this skill's build.sh by the steps below.
---

Compile this repo's working tree in a KVM test machine:
1. Start the machine with the `kvm-start` skill.
2. Run this skill's `build.sh kvm/<machine>.sh` from inside the repo; it copies the working tree, uncommitted changes included, into a fresh `~/<repo name>` in the machine and runs make there, against the machine's kernel.
3. Add make arguments after the machine file to build one target instead of the Makefile's default one.
4. Read its exit status: 0 when make built the target, 2 when make failed, 255 when the machine was unreachable.
5. List what it built with `kvm/<machine>.sh ssh 'ls ~/<repo name>'`.
6. Check that a kernel module fits the machine's kernel: the first word of `kvm/<machine>.sh ssh 'modinfo -F vermagic ~/<repo name>/<module>.ko'` equals `kvm/<machine>.sh ssh uname -r`.
7. Start the machine with the `kvm-start` skill and run it again on exit 255.
8. Read make's `error:` lines on exit 2; a path under `~/<repo name>` in the machine is the same path in the repo.
9. Fix the code in the repo on the host, not in the machine's copy, since the next run replaces that copy.
10. Add a package the build lacks to `PACKAGES` in `kvm/lib/machine.sh` and to `kvm/packages.txt` when make reports a missing tool or kernel build folder.
11. Rebuild the machine with `kvm/<machine>.sh down && kvm/<machine>.sh up` after a package change.
12. Relay the errors to the user when the fix is unclear.
