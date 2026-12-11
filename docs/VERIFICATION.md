# Verification

Environment: **Windows 7 SP1 x64 (NT 6.1.7601)**, single-CPU VM, the runtime was
loaded by a *real* MSYS2 3.6-era userland (the `usr/` tree of Git for Windows
copied to a scratch root, plus official MSYS2 packages) — i.e. the DLL was
exercised by programs it was not compiled with.

## 1. Static: import table vs the DLLs of the actual machine

`scripts/verify-win7-imports.py` parses the PE import/export tables directly (no
external tools) and checks every imported symbol against the export table of the
DLL installed in `C:\Windows\System32`:

```
$ python scripts/verify-win7-imports.py msys-2.0.dll
kernel32.dll      248 imports  all present
ntdll.dll         130 imports  all present

OK: every import exists in the DLLs installed on this machine.
```

The same audit on the **same tree without patch 0002** (i.e. the plain MSYS2
3.6.12 runtime, built with the same compiler) reports exactly the four Windows
8+ symbols that patch 0002 removes:

```
kernel32.dll      249 imports  MISSING: GetSystemTimePreciseAsFileTime, PrefetchVirtualMemory
ntdll.dll         132 imports  MISSING: RtlWaitOnAddress, RtlWakeAddressSingle

4 missing import(s) - this build will not load on this Windows version.
```

And indeed: dropping that DLL into the test root makes `bash.exe` exit
immediately without output, while the Win7 build starts fine.

## 2. Runtime

| Area | Check | Result |
| --- | --- | --- |
| identity | `uname -a` / `/proc/version` | `MSYS_NT-6.1-7601 … 3.6.12-4dd76369.x86_64 … Msys` (MSYS mode) and `MINGW64_NT-6.1-7601 …` with `MSYSTEM=MINGW64` |
| root/mounts | `mount` | root = install dir, `/bin` → `usr/bin`, `/etc/fstab` `none / cygdrive` ⇒ drives at `/c`, `/d` |
| processes | `/proc`, `ps`, `/proc/self/cmdline`, `/proc/meminfo`, `/proc/cpuinfo` | ok |
| fork/exec | 150 nested `( true )`, pipelines, `xargs -P4`, background jobs | ok, 150 forks ≈ 2 s |
| signals | `kill -TERM` on an msys child (exit 143), `kill -0` polling | ok |
| time | `date`, `perl -MTime::HiRes` `time`/`clock_gettime(CLOCK_MONOTONIC)` | ok (sub-ms resolution ⇒ the `GetSystemTimePreciseAsFileTime` fallback works) |
| uinfo | `id`, `whoami`, `ls -ln`, group list | ok (group *names* resolve to `None`, same as 3.4 — pre-existing) |
| file I/O | `dd` 16 MB + `sha256sum`, `tar`, long/UTF-8 paths with spaces | ok |
| symlinks | default = deep copy (MSYS2 behaviour), `MSYS=winsymlinks:lnk` = real symlink | ok |
| sockets | `socketpair`, TCP listen/accept/connect between forked processes | ok |
| threads | `perl` ithreads | ok |
| PTY | `mintty -e bash -c 'tty; stty size'` | `tty` → `/dev/pty9`, `stty size` → `21 80`, 200-line pipeline through the pty ok |
| console | `start /wait … bash.exe -c tty` in a real Windows console | `tty` → `/dev/cons0` |
| MSYS2 interop | `MSYS2_ARG_CONV_EXCL`, `MSYS_NO_PATHCONV`, `MSYS2_ENV_CONV_EXCL`, `ORIGINAL_PATH`, empty env vars, `SHELL=/usr/bin/bash` | ok |
| Windows 7 quirks | `fork`, console mode, `tty`, `ps` on a box where Cygwin 3.5+ refuses to run | ok |

Programs from the **official MSYS2 repositories** (all built against 3.6.12)
running on this DLL: `bash` 5.3.20, `coreutils` 9.0, `pacman` 6.1.0 (`-Sy`,
`-S`, `-U` transactions including post-install scripts), `make` 4.4.1,
`openssh` 10.6p2, `perl`, `vim` 9.2, `gnupg`, `gettext`, `ncurses` tools.

## 3. Known non-issues (identical on the stock 3.4 runtime of the same machine)

* `perl` `socketpair` written and read back in the same process blocks.
* `flock(LOCK_EX|LOCK_NB)` returns `EINVAL`.
* `perl -e '-d "/d"'` (stat on a drive root) fails.
* `ln -s` creating a *copy* by default — that is the MSYS2 patch 0019 behaviour,
  not a bug (`MSYS=winsymlinks:lnk` gives real symlinks).

## 4. Not tested

* Cygwin/MSYS2 test suites (`make check`) were not run.
* sshd / cygserver, `strace`/`cygcheck` from the runtime package (not built here,
  see BUILD.md about `--with-cross-bootstrap`).
* ConPTY (`CYGWIN=enable_pcon`) — Windows 7 has no pseudo consoles at all.
* Suspend/resume, `fork()` under a job object, GDB-based debugging.

## 5. No stray console window (Windows 7 "black window" bug)

Scenario: a console program started from a process chain without a console —
exactly what mintty/Explorer/shortcuts do.  `scripts/gui-run.exe` (GUI
subsystem, `DETACHED_PROCESS`, stdio on NUL) reproduces it without needing a
terminal; `scripts/verify-console-window.ps1` counts the `ConsoleWindowClass`
windows that become visible meanwhile.

| `cygwin-console-helper.exe` | visible console windows |
| --- | --- |
| absent (the state our packages were in before) | **1** — a black window titled `C:\msys64\usr\bin\bash.exe` |
| present (built from the same 3.6.12 tree, in the `msys2-runtime` package) | **0** |

Also verified with the helper in place: the console really exists and works —
`cmd //c ver`, `ipconfig //all` run from that console-less chain produce normal
output, i.e. native console programs still get a (hidden) console.

Reference points, same harness on the same machine:

* Git for Windows' own `msys2-runtime` 3.4.10 + its helper: 0 visible windows
  (so the mechanism itself is sound on this box);
* our 3.6.12 without the helper: 1 visible window;
* our 3.6.12 with the helper: 0 visible windows.

The helper is not needed on Windows 10/11 for the mintty case (ConPTY), but it
is still used for the `argc == 4` pseudo-console hand-over, so it is part of the
package on every Windows version.

## 6. Enter in a raw-mode TUI over the nat pipe (patch 0003)

Scenario: a native TUI — `pi`, `nvim`, `helix` — running inside mintty on
Windows 7, where ConPTY does not exist.  `vtty`'s `bridge.exe` injects
`spoof.dll` into `node.exe`, which fakes the handful of console APIs a TUI
probes and then reads the inherited pty handle directly (no console, and no
`cygwin-console-helper.exe` on that path).

Before patch 0003 the master's nat-pipe path rewrote every CR to LF — that
conversion assumes the data is on its way into a console.  The bridge therefore
saw `0a` for Enter, and a terminfo TUI reads `0a` as `Ctrl+J`: pressing Enter
inserted a newline and never submitted the prompt.  A cygwin program reading
the same pty (`od`, `dd`, the shell itself) always saw `0d`, which is why only
the TUI was affected — and why nothing looked wrong from inside the terminal.

Patch 0003 honours `ICRNL`, exactly like the pty's own line discipline on the
cygwin-reader path: cooked ptys keep the CR->LF rewrite (console programs do
not change), raw ptys pass the bytes through.

| reader of the pty       | runtime            | Enter byte |
| ----------------------- | ------------------ | ---------- |
| cygwin (`od`/`dd`/bash) | any                | `0d`       |
| native, via the bridge  | before the patch   | `0a`       |
| native, via the bridge  | with patch 0003    | **`0d`**   |

Reproduced and verified on Windows 7 SP1 x64: mintty → `bridge.exe node
raw.js` in raw mode, Enter pressed → `0d`; `pi 1.9.1` in the same window then
submits `/quit` as expected.
