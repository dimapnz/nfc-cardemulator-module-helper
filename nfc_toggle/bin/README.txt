Third-party binaries in this directory:

  aarch64/busybox, armv7/busybox, x86_64/busybox, x86/busybox
  Unmodified BusyBox 1.36.1 binaries extracted from Alpine Linux
  busybox-static 1.36.1-r31 packages (Alpine 3.20 main).
  They are used only as a portable `inotifyd` fallback on devices where
  neither system toybox/busybox nor root-solution busybox provides inotifyd.

License: GPL-2.0-only (BusyBox). See COPYING.GPL-2.0 and
https://git.alpinelinux.org/aports/tree/main/busybox
Source code: https://busybox.net/downloads/busybox-1.36.1.tar.bz2

These are standalone executables invoked as `busybox inotifyd ...`; they are
not linked with the module's GPL-3.0 shell/awk scripts.
