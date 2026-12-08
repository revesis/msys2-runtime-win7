# Installing the runtime

There are two very different situations.

## A. Replacing the runtime of an existing MSYS2 / Git for Windows

The runtime is a single DLL. Stop every process that lives in the installation,
then overwrite it:

```sh
# MSYS2
cp msys-2.0.dll /c/msys64/usr/bin/msys-2.0.dll
# Git for Windows (two copies!)
cp msys-2.0.dll "/c/Program Files/Git/usr/bin/msys-2.0.dll"
cp msys-2.0.dll "/c/Program Files/Git/bin/msys-2.0.dll"      # if present
```

Check it:

```sh
/c/msys64/usr/bin/bash.exe --login -c 'uname -a'
MSYS_NT-6.1-7601 … 3.6.12-4dd76369.x86_64 … x86_64 Msys
```

Notes:

* In MSYS2 `msys2-runtime` is a core package: `pacman -Syu` will replace the DLL
  again. Add `IgnorePkg = msys2-runtime msys2-runtime-devel msys2-runtime-debug`
  to `/etc/pacman.conf` (the official binaries need Windows 8.1+, so an upgrade
  would brick the shell).
* Restore = copy the original DLL back (keep a backup).
* If a shell that had the old DLL loaded starts failing `fork()` with
  `child_copy: dll data read copy failed … Win32 error 299`, just open a new
  shell — that is the DLL file changing under a live process.

## B. Building a complete `C:\msys64` on Windows 7 from scratch

The MSYS2 installer refuses to run on Windows 7 (`Cygwin is not supported on this
Windows version`) and `setup-x86_64.exe` for Cygwin does the same, so the base
system has to be assembled by hand from the official packages. What was done
here:

1. **Mirror** — `https://mirrors.ustc.edu.cn/msys2/` (`repo.msys2.org` works too;
   the tuna mirror did not answer from this machine).

2. **Resolve and download the base set.** `msys/x86_64/msys.db` is a
   zstd-compressed tar of per-package `desc` files; walking `%DEPENDS%` from
   `pacman` + `filesystem` + the usual core tools gives 64 packages / 37 MB
   (`pacman`, `bash`, `coreutils`, `curl`, `gnupg`, `openssl`, `ca-certificates`,
   `ncurses`, `libintl`/`libiconv`/`libreadline`, `xz`/`zstd`/`bzip2`/`gzip`/`tar`,
   `sed`/`grep`/`gawk`/`findutils`/`diffutils`/`less`/`which`, …). Put them in
   `C:\msys64\var\cache\pacman\pkg`.

3. **Unpack** them into `C:\msys64` with *Cygwin's* `tar` (it creates real
   symlinks the same way MSYS2 does):
   `for f in var/cache/pacman/pkg/*.pkg.tar.zst; do tar -xf "$f" -C .; done`

4. **Add this runtime**: copy `msys-2.0.dll`, the runtime utilities
   (`cygpath`, `ps`, `mount`, `kill`, `ldd`, …), `usr/sbin/cygserver.exe`,
   `usr/include`, `usr/lib` from the build's install tree — see
   `scripts/build-msys2-runtime.sh` and `scripts/mkpkg.sh`.

5. **Configure pacman**:
   * `etc/pacman.d/mirrorlist.msys` / `mirrorlist.mingw`: put the working mirror
     first.
   * `etc/pacman.conf`: `SigLevel = Never` (a hand-written `installed.db` has no
     initialised keyring; `pacman-key --init && pacman-key --populate msys2`
     restores real verification later).
   * `etc/pacman.conf`:
     `IgnorePkg = msys2-runtime msys2-runtime-devel msys2-runtime-debug`.
   * `etc/fstab` (shipped by the `filesystem` package) must keep
     `none / cygdrive binary,posix=0,noacl,user 0 0` so that drives appear as
     `/c`, `/d` like in a normal MSYS2.

6. **Register the packages with pacman** — the files are already on disk, so let
   pacman re-install them from the cache and run the post-install scripts:

   ```sh
   pacman -U --noconfirm --overwrite '*' /var/cache/pacman/pkg/*.pkg.tar.zst
   ```

7. **First-start scripts**: `/etc/profile` runs `/etc/post-install/*.post` while
   `/etc/mtab` does not exist. `06-windows-files.post` needs `cygpath`, so if the
   runtime utilities are not there yet it aborts; rerun it by hand
   (`. /etc/post-install/06-windows-files.post`) and then remove the
   `/etc/post-install` directory.

8. **Make the runtime a package** (`scripts/mkpkg.sh`, run from the workspace,
   builds three:
   `msys2-runtime`, `msys2-runtime-devel`, `msys2-runtime-debug`, version
   `3.6.12-1` — the same version the repositories carry, so dependency
   resolution is satisfied and a plain `pacman -S <pkg>` will not pull the
   official runtime back in):

   ```sh
   pacman -U --overwrite '*' localpkg/*.pkg.tar.zst
   pacman -Qo /usr/bin/msys-2.0.dll      # -> msys2-runtime 3.6.12-1
   ```

9. **Fill it up**: `pacman -Sy` then e.g.
   `pacman -S make pkgconf openssh perl vim nano bash-completion procps-ng
   psmisc util-linux time rebase zip unzip file wget`.

Result here: 91 packages / ~470 MB, `pacman -Sy` fetches all six database files,
`pacman -S` installs and runs the packages, `make`/`openssh`/`perl`/`vim` work.

### Starting it

* `C:\msys64\msys2_shell.cmd` (no mintty installed ⇒ plain Windows console;
  `pacman -S mintty` if you want one), or
* `C:\msys64\usr\bin\bash.exe --login`.

When starting the shell from another MSYS environment (another MSYS2, Git for
Windows, …) pass `MSYSTEM=MSYS` explicitly: patch 0017 forces the `MSYSTEM`
variable from the Windows environment into the child, so otherwise a
`MSYSTEM=MINGW64` from the parent wins and `/etc/profile` builds a MINGW-style
`PATH`.

If you ever hit `fork: Resource temporarily unavailable` on a machine with many
DLLs installed, exit all MSYS2 processes and run
`C:\msys64\usr\bin\rebase.exe -si` (or reinstall the affected packages) — the
usual address-space collision problem of Cygwin-family runtimes.
