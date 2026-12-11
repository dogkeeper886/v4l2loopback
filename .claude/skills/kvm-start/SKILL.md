---
description: >-
  An agent starts a KVM test machine by its own ideas. The repo keeps each
  machine in a file under kvm/, and a machine's state changes between
  sessions: missing, shut off after a host reboot, or running. A command
  guessed for one state fails on another. This skill asks the agent to start
  a machine with its kvm/ file's up command, which handles every state, by
  the steps below.
---

Start a KVM test machine from its file in kvm/:
1. Pick the machine file in `kvm/`, asking the user when more than one fits.
2. Run `kvm/<machine>.sh up` in the background, since creating a machine takes minutes.
3. Read its last line, which names the machine's address.
4. Relay its error to the user when it fails.
