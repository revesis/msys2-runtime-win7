MSYS2 runtime **3.6.12** (the version MSYS2 ships today) built so that
`msys-2.0.dll` loads and runs on **Windows 7 SP1 x64**.

```
$ uname -a
MSYS_NT-6.1-7601 WIN-IQ2EESSHESU 3.6.12-4dd76369.x86_64 2026-12-08 12:43 UTC x86_64 Msys
```

Built on a Windows 7 SP1 x64 machine with the `C:\cygwin64` (Cygwin 3.6.12,
gcc 13.2.1) toolchain as host, from the exact source state of the official
`msys2-runtime 3.6.12-1` package (upstream `newlib-cygwin` tag `cygwin-3.6.12`
+ the 47 patches of `MSYS2-packages/msys2-runtime`) plus the Win7/Win8 port
(see the repository's `patches/`).

## Assets

| File | What it is |
| --- | --- |
| `msys-2.0.dll` | the runtime, stripped, 3.9 MB — drop-in replacement |
| `msys-2.0.dbg` | separate debug info (GNU debuglink target) |
| `libmsys-2.0.a` | import library generated with the DLL |
| `msys2-runtime-3.6.12-1-x86_64.pkg.tar.zst` | pacman package: DLL + runtime utilities (`cygpath`, `ps`, `mount`, `kill`, `ldd`, …) + `cygserver` + man pages |
| `msys2-runtime-devel-3.6.12-1-x86_64.pkg.tar.zst` | pacman package: `/usr/include`, `/usr/lib` (`libc.a`, `crt0.o`, `libmsys-2.0.a`, `libcygwin.a` → `libmsys-2.0.a`) |
| `msys2-runtime-debug-3.6.12-1-x86_64.pkg.tar.zst` | pacman package: `msys-2.0.dbg` |
| `cygwin-console-helper.exe` | the native helper that makes the runtime create its console **hidden** (see below); also inside the `msys2-runtime` package |
| `msys2-runtime-3.6.12-win7-src.tar.gz` | the complete patched source tree (git archive of the `win7-support` state) |

```
5f44bb7253f868128ef4b8daf2a10f6246bc495ffe0923c05af1ff361e801043  msys-2.0.dll
0945bc504c05d0e724e408c3e36a12fcd8d818b963bfbcc5ac3bd8c6a43cd5b8  msys-2.0.dbg
3f060f802ad52694c77963b8ba5da1336d7313380a0898fd18bd2f0eb8e642e3  libmsys-2.0.a
567dfb989705dadabe341835319516ea5af572e328ac8b51c09707ec954aa96c  cygwin-console-helper.exe
b9e794be5501ba7280a90c6e9df75484d7d668ac7f429134f72afe04ff693da7  msys2-runtime-3.6.12-1-x86_64.pkg.tar.zst
5236e822d6a6c428d09c6168510390543d829c48416948339dd93804f4bfd29f  msys2-runtime-devel-3.6.12-1-x86_64.pkg.tar.zst
3ccd236866a952816550c2eb1c194a3b1c588c7e19acf2eb6e8d1ec21968c02e  msys2-runtime-debug-3.6.12-1-x86_64.pkg.tar.zst
3fc396b99b27ad763d9e3d889a805f9b01eccd31ba0d383595e2993ae5baa7f6  msys2-runtime-3.6.12-win7-src.tar.gz
```

## Install

Drop-in (stop every process of the installation first):

```sh
cp msys-2.0.dll /c/msys64/usr/bin/msys-2.0.dll
# Git for Windows keeps a second copy:
cp msys-2.0.dll "/c/Program Files/Git/usr/bin/msys-2.0.dll"
cp msys-2.0.dll "/c/Program Files/Git/bin/msys-2.0.dll"
```

or, inside MSYS2, with the packages (they carry the same version as the official
repository, so `pacman -Syu` will not pull the Windows-8.1-only official runtime
back in — still, `IgnorePkg = msys2-runtime msys2-runtime-devel msys2-runtime-debug`
in `/etc/pacman.conf` is recommended):

```sh
pacman -U --overwrite '*' msys2-runtime-debug-3.6.12-1-x86_64.pkg.tar.zst \
    msys2-runtime-devel-3.6.12-1-x86_64.pkg.tar.zst \
    msys2-runtime-3.6.12-1-x86_64.pkg.tar.zst
```

## Verified

* Import table audited against the real `kernel32.dll` / `ntdll.dll` of Windows 7
  SP1: all 248 kernel32 and 130 ntdll imports exist. The same tree built without
  the Win7 patches imports four Windows 8+ symbols
  (`PrefetchVirtualMemory`, `RtlWaitOnAddress`, `RtlWakeAddressSingle`,
  `GetSystemTimePreciseAsFileTime`) and does not load at all.
* fork/exec, pipes, signals, sockets, pthreads, `/proc`, `ps`, PTY
  (`/dev/pty9` under mintty), real console (`/dev/cons0`), MSYS2 path/env
  conversion, high-resolution clocks, symlink policies — all ok.
* **No more black console window** when a GUI process (mintty, Explorer, a
  shortcut) starts a console program.  The runtime wants to create an
  *invisible* console via `winsup/utils/mingw/cygwin-console-helper.exe`;
  `--with-cross-bootstrap` had skipped that subdirectory, so the package had no
  helper and `console.cc` fell back to `AllocConsole()` → a visible window titled
  with the exe path.  The helper is now built from the same tree (a native MinGW
  CUI program, no `msys-2.0.dll` dependency) and shipped inside the
  `msys2-runtime` package.  Measured with a windowless (GUI-subsystem) parent,
  as mintty does it: helper absent → 1 visible `ConsoleWindowClass`; helper
  present → 0, while `cmd //c ver` and `ipconfig //all` still work normally.
* Official MSYS2 repository binaries run on it: `bash` 5.3.20, `coreutils` 9.0,
  `pacman` 6.1.0 (transactions + post-install scripts), `make` 4.4.1,
  `openssh` 10.6p2, `perl`, `vim` 9.2, `gnupg`, … A whole `C:\msys64` was
  bootstrapped from scratch on Windows 7 with this DLL (91 packages).

Not built: `cygcheck`/`strace`/`ldh` (need a MinGW cross compiler in the build
host, `setup-x86_64.exe` does not run on Windows 7) and the documentation.
Details and pitfalls: `docs/BUILD.md`, `docs/VERIFICATION.md`, `docs/INSTALL.md`
in the repository.

## Update 2026-12-11 — Enter key in raw-mode TUIs (patch 0003)

Republished assets. One line changed in `fhandler/pty.cc`: the master rewrote
CR to LF on the nat-pipe path, which is where a **non-cygwin** program in the
foreground (without a pseudo console) reads its input. That rewrite assumes the
bytes are on their way into a console; a bridge that reads the pty handle
directly — `vtty`'s `bridge.exe` + `spoof.dll`, i.e. how `pi`, `nvim`, `helix`
run on Windows 7 — got no such translation from anywhere once the pty is in raw
mode. Result: **Enter arrived as LF, and every terminfo TUI read it as
`Ctrl+J`**, inserting a newline instead of submitting. Cygwin readers (`od`,
`dd`, the shell) always saw `0d`, so the bug was invisible from the terminal.

The rewrite now honours `ICRNL`, exactly like the pty's own line discipline:
cooked ptys keep CR->LF (console programs unchanged), raw ptys pass the bytes
through. Verified on Windows 7 SP1 x64: through the bridge the Enter byte went
from `0a` to `0d`, and `pi` 1.9.1 accepted `/quit` again.

New sha256:

```
d3945260aa8adfbd38f63a83356211296e9a8ec89f58e2f74b76e29f02827094  msys-2.0.dll
03a80b59bf8719d56bd5c8d76600220a9b5201e89c3d0753d10ad33f144b375a  msys-2.0.dbg
8d2f43e4b36b5a6c8d797d834c2668458a6630cf7f8b4bee5908e7f7133370a9  libmsys-2.0.a
4c1cca4a9974a507cbc8cb0caeb8913081d60befc8d4aea825ee95ca6e4174f7  cygwin-console-helper.exe
```
