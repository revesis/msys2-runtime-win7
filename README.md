# msys2-runtime-win7

The **MSYS2 runtime 3.6.12** built so that `msys-2.0.dll` loads and runs natively
on **Windows 7 SP1 x64**.

MSYS2 dropped Windows 7/8 support when it moved from `msys2-runtime` 3.4
(Cygwin 3.4) to 3.5 — and the MSYS2 runtime is a fork of Cygwin, so the same
series of 2022-11-15 upstream commits ("drop Windows 7 and Windows 8 support")
plus the later hard Windows 8/8.1 dependencies are what breaks it.

This repository is the MSYS2 side of that port: it takes the exact source state
of the current official `msys2-runtime` package (upstream `newlib-cygwin` tag
`cygwin-3.6.12` + the 47 patches of
[`MSYS2-packages/msys2-runtime`](https://github.com/msys2/MSYS2-packages/tree/master/msys2-runtime))
and adds the Windows 7/8 support back on top, as a **separate patch**, so the
"plain latest MSYS2" state stays untouched and one can always build either.

* Patch series:
  * [`patches/0001-msys2-runtime-patches-for-cygwin-3.6.12.patch`](patches/0001-msys2-runtime-patches-for-cygwin-3.6.12.patch)
    — the 47 upstream MSYS2 patches, squashed (75 files). This is exactly what
    `msys2-runtime 3.6.12-1` in the MSYS2 repositories is built from.
  * [`patches/0002-restore-windows-7-8-support.patch`](patches/0002-restore-windows-7-8-support.patch)
    — the Win7/Win8 port (19 files): reverts the capability handling that was
    dropped in Cygwin 3.5, removes the Win8+ APIs 3.6 added, plus the gcc-13
    `-Werror` build fixes.
  * [`patches/0003-pty-keep-cr-in-raw-mode.patch`](patches/0003-pty-keep-cr-in-raw-mode.patch)
    — one line in `fhandler/pty.cc`: the master rewrote CR to LF on the
    nat-pipe path, which broke Enter in every raw-mode TUI reached through a
    bridge that reads that pipe directly (see
    [`docs/VERIFICATION.md` §6](docs/VERIFICATION.md)).
* Build instructions + pitfalls: [`docs/BUILD.md`](docs/BUILD.md)
* Verification (import-table audit + runtime tests): [`docs/VERIFICATION.md`](docs/VERIFICATION.md)
* Installing it into an existing MSYS2 / Git for Windows, or bootstrapping a
  whole `C:\msys64`: [`docs/INSTALL.md`](docs/INSTALL.md)
* Prebuilt artefacts (DLL, `.dbg`, import library, the three pacman packages
  and the complete patched source tree) are attached to the release
  [`v3.6.12-win7`](https://github.com/revesis/msys2-runtime-win7/releases/tag/v3.6.12-win7).

```
$ uname -a
MSYS_NT-6.1-7601 WIN-IQ2EESSHESU 3.6.12-4dd76369.x86_64 2026-12-08 12:43 UTC x86_64 Msys
```

(`3.6.12-<commit>` is what MSYS2's own runtime reports as well — patch 0047 of
the series makes `uname` print the msys2-runtime commit.)

## Patch 0001 — the MSYS2 layer (unchanged upstream work)

Nothing in here is ours, it is simply the source state of the official package.
Roughly, the 47 patches give Cygwin:

| Area | Change |
| --- | --- |
| Naming | `msys-2.0.dll`, `msys.def`, `libmsys-2.0.a`, `msys_crt0`, `\\.\pipe\msys-*` pipe prefix |
| Paths | root at `/usr`, drives mounted as `/c`, fstab mount sorting, deep-copy symlinks by default (`MSYS=winsymlinks:lnk` for real ones), trailing-slash handling of `/` |
| Native interop | argument / environment variable path conversion with `MSYS2_ARG_CONV_EXCL`, `MSYS_NO_PATHCONV`, `MSYS2_ENV_CONV_EXCL`, `ORIGINAL_PATH`, POSIX-ified `SHELL`, empty env values |
| System identity | `MSYSTEM`-driven `uname` (`MSYS_NT-*`, `MINGW64_NT-*`, …), `TERM=msys`→`cygwin` rewriting |
| Console | `enable_pcon` pseudo-console, `GenerateConsoleCtrlEvent` emulation, gentler `kill` of native processes, console mode preservation |
| Misc | no cygheap sharing between runtime versions, `uname -v` shows the msys2-runtime commit, docs/texinfo build skipped |

## Patch 0002 — Windows 7/8 support

**1. Reverts the "drop Windows 7/8 support" series** (adapted to 3.6 sources):

| Area | Restored |
| --- | --- |
| `wincap.cc/.h` | `wincap_7`, `wincap_8` entries and the capability flags that were removed (`has_precise_system_time`, `has_microsoft_accounts`, `needs_query_information`, legacy `FAST_CWD`, 44-bit `MMAP_STORAGE_HIGH`, …) |
| `wincapc::init()` | picks `wincap_7` (6.1), `wincap_8` (6.2/6.3), `wincap_8_1` or Win10/11 instead of unconditionally assuming 8.1 |
| `local_includes/memory_layout.h` | `MMAP_STORAGE_HIGH` is a runtime value again |
| `path.cc`, `local_includes/cygheap.h` | legacy FAST_CWD handling and version detection |
| `times.cc`, `clock.cc` | `GetSystemTimePreciseAsFileTime` falls back to `GetSystemTimeAsFileTime` |
| `fhandler/pty.cc`, `fhandler/termios.cc` | the console-helper process that works around broken `AttachConsole` on Win7 |
| `fhandler/console.cc` | small console input record buffer workaround |
| `uinfo.cc`, `flock.cc`, `sigproc.cc` | Microsoft-account detection, pre-Win8 console handle checks |

**2. Removes Windows 8+ dependencies that 3.6 introduced** (not present in 3.4):

| API | DLL / since | Why it matters | Fix |
| --- | --- | --- | --- |
| `PrefetchVirtualMemory` | kernel32 / Win8.1 | **static import** ⇒ the DLL would not even load on Win7 | autoload |
| `RtlWaitOnAddress`, `RtlWakeAddressSingle` | ntdll / Win8 | static import used by the new single-step workaround | `GetProcAddress`, workaround skipped when absent |
| `GetSystemTimePreciseAsFileTime` | kernel32 / Win8 | static import after the capability flag was removed | autoload |

**3. Build fixes** for gcc 13 + the 2023 vintage w32api headers: drop `-Werror`,
add `-Wno-narrowing`.

## Branch layout of the working tree this was built from

```
ed54dcf  tag upstream-cygwin-3.6.12     upstream newlib-cygwin, cygwin-3.6.12
  └─ 54d875a  msys2-3.6.12              ← + patch 0001  (identical to official msys2-runtime 3.6.12)
       └─ 4dd7636  win7-support         ← + patch 0002  (runs on Win7)
```

i.e. patch 0001 is `git diff cygwin-3.6.12..msys2-3.6.12` and patch 0002 is
`git diff msys2-3.6.12..win7-support`; both `.patch` files are `git format-patch`
output and apply with `git am` / `git apply` / `patch -p1`.

## Verification in one paragraph

The DLL imports 248 functions from `kernel32.dll` and 130 from `ntdll.dll`, and
**all of them exist in the export tables of the real Windows 7 SP1 DLLs** of the
machine it was tested on (`scripts/verify-win7-imports.py`; the non-Win7 build
fails the same audit with exactly the four Win8+ symbols listed above). On
Windows 7 SP1 x64 the runtime passes fork/exec, pipes, signals, sockets,
pthreads, `/proc`, `ps`, PTY (`/dev/pty9` via mintty) and real console
(`/dev/cons0`) tests, and MSYS2 3.6-era binaries from the official repositories
(`bash`, `coreutils`, `pacman`, `make`, `openssh`, `perl`, `vim`) run on it.
The Windows 7 "black console window" that appears when a GUI process (mintty,
Explorer, a shortcut) starts a console program is fixed too: the
`msys2-runtime` package now ships `cygwin-console-helper.exe` (a native MinGW
helper built from the same tree — `--with-cross-bootstrap` otherwise skips it),
so the console is created hidden as upstream intends — see
[`docs/VERIFICATION.md`](docs/VERIFICATION.md) §5 and
[`docs/BUILD.md`](docs/BUILD.md) §8.
Details: [`docs/VERIFICATION.md`](docs/VERIFICATION.md).

## Licensing

See [`LICENSE-NOTES.md`](LICENSE-NOTES.md). In short: the patched `winsup/**`
code stays LGPL-3.0-or-later / GPL-3.0-or-later as upstream, the scripts and
docs here are under the same terms for simplicity.
