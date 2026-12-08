# Building the MSYS2 runtime for Windows 7

Everything below was done on **Windows 7 SP1 x64** with a **Cygwin 3.6.12 x86_64**
installation in `C:\cygwin64` as the *host* toolchain (gcc 13.2.1, binutils 2.41,
make, autoconf 2.72, automake 1.16.5, libtool 2.4.7, perl 5.36, bison, flex).
The MSYS2 runtime is a Cygwin fork, so a Cygwin host can build it — the result is
a `msys-2.0.dll` that MSYS2 binaries can load.

> Cygwin is only the *compiler host* here. Nothing of it ends up in the result:
> the build is configured with `--host=x86_64-pc-cygwin --target=x86_64-pc-cygwin`
> but the MSYS2 patches rename everything (`msys-2.0.dll`, `msys_crt0`,
> `libmsys-2.0.a`) and `-D__MSYS__` switches the patched code to the MSYS variant.

## 1. Sources

```sh
cd /d/c/msys2
# note: core.autocrlf MUST be off, otherwise configure dies on $'\r'
git -c core.autocrlf=false clone --depth 1 --branch cygwin-3.6.12 --single-branch \
    https://sourceware.org/git/newlib-cygwin.git msys2-runtime
cd msys2-runtime

# upstream tag cygwin-3.6.12 == ed54dcfd953ac0798802d3ef9deec5ff11edb47b
git tag upstream-cygwin-3.6.12

# the MSYS2 packaging deletes these two files before applying its patches
rm -f winsup/cygwin/msys2_path_conv.cc winsup/cygwin/msys2_path_conv.h

# patch 0001 = the 47 MSYS2-packages patches (same order as the PKGBUILD)
git apply ../msys2-runtime-win7/patches/0001-msys2-runtime-patches-for-cygwin-3.6.12.patch
git checkout -b msys2-3.6.12 && git add -A && git commit -m "MSYS2 runtime patches for cygwin 3.6.12"

# patch 0002 = Windows 7/8 support
git checkout -b win7-support
git apply ../msys2-runtime-win7/patches/0002-restore-windows-7-8-support.patch
git commit -am "Restore Windows 7/8 support"
```

## 2. `winsup/configure` is not in git

The generated autotools files are not tracked, so `winsup/autogen.sh` has to run
once **in the source tree** (otherwise the top-level configure thinks `winsup/`
does not exist and only builds newlib):

```sh
/c/cygwin64/bin/bash.exe -lc 'export PATH=/usr/local/bin:/usr/bin;
  cd /cygdrive/d/c/msys2/msys2-runtime/winsup && sh ./autogen.sh'
```

## 3. Build

```sh
cd /d/c/msys2                       # workspace: contains msys2-runtime/, build/, stage/
C=$(git -C msys2-runtime rev-parse HEAD)
/c/cygwin64/bin/bash.exe -lc "cd /cygdrive/d/c/msys2 && COMMIT=$C \
    sh msys2-runtime-win7/scripts/build-msys2-runtime.sh"
```

The script takes its directories from the current directory (`WS`, `SRC`,
`BUILD`, `STAGE`, all overridable through the environment) and prints them.

which is (see the script for the full version):

```sh
FLAGS="-O2 -pipe -ggdb -D__MSYS__ -DCYGPORT_RELEASE_INFO=3.6.12"
CFLAGS="$FLAGS" CXXFLAGS="$FLAGS" "$SRC/configure" \
    --prefix=/usr --exec-prefix=/usr --sysconfdir=/etc --localstatedir=/var \
    --build=x86_64-pc-cygwin --host=x86_64-pc-cygwin --target=x86_64-pc-cygwin \
    --disable-doc --disable-dumper --with-cross-bootstrap \
    --with-msys2-runtime-commit="$COMMIT"
make -j8
```

* **`-D__MSYS__` is mandatory.** The MSYS2 patches use `#ifdef __MSYS__` to pick
  the MSYS code paths. MSYS2's own gcc has target `x86_64-pc-msys` and predefines
  it; the Cygwin gcc is `x86_64-pc-cygwin` and predefines only `__CYGWIN__`.
  Without it the DLL link fails with
  `cannot export msys_dll_init: symbol not defined` /
  `undefined reference to msys_detach_dll`.
* `-DCYGPORT_RELEASE_INFO=3.6.12` keeps `mkvers.sh` from calling git and adding
  `-dirty` (the tree is a real git repo with local commits).
* `--disable-doc` avoids xmlto/docbook-xsl, `--disable-dumper` avoids libbfd.
* `--with-cross-bootstrap` skips `winsup/utils/mingw` (cygcheck, strace, ldh,
  cygwin-console-helper), which needs a MinGW cross compiler. Drop it if you
  have `x86_64-w64-mingw32-gcc/g++` + `i686-w64-mingw32-gcc` and mingw zlib in
  the build host (in this environment `setup-x86_64.exe` refuses to run on Win7,
  so those packages could not be installed).
* `--with-msys2-runtime-commit=` makes `uname -v` print the runtime commit.

## 4. Pitfall: the utilities link against the host's `cygwin1.dll`

`make` finishes happily, but every program in `dest/usr/bin`
(`cygpath.exe`, `ps.exe`, `mount.exe`, `kill.exe`, …) imports **`cygwin1.dll`**
instead of `msys-2.0.dll`, i.e. they only run under Cygwin. Reason: those tools
do not list the runtime library, they get `-lcygwin` from the gcc specs, and in a
cross-host setup that resolves to the *host's* `/usr/lib/libcygwin.a` and
`/usr/lib/crt0.o` (which references `cygwin_crt0`, while the msys `crt0.o`
references `msys_crt0`).

The script fixes it with a two-pass install:

```sh
make install DESTDIR=$STAGE tooldir=/usr
mkdir -p $BUILD/compat
cp $STAGE/usr/lib/libmsys-2.0.a $BUILD/compat/libcygwin.a   # our import library
(cd x86_64-pc-cygwin/winsup/utils && rm -f *.exe && \
   make LDFLAGS="-B$STAGE/usr/lib/ -L$BUILD/compat -L$STAGE/usr/lib")
# same for winsup/cygserver, then:
make install DESTDIR=$STAGE tooldir=/usr
```

`-B$STAGE/usr/lib/` makes gcc pick our `crt0.o`/`libc.a` (built with `-D__MSYS__`)
for the start files, `-L$BUILD/compat` makes `-lcygwin` resolve to our import
library. The script then asserts that no `*.exe` in the install tree still
imports `cygwin1.dll`.

## 5. Packaging the DLL

```sh
# strip + split debug info, exactly like the MSYS2 PKGBUILD does
objcopy --add-gnu-debuglink=/dev/null --only-keep-debug msys-2.0.dll msys-2.0.dbg
objcopy -g --add-gnu-debuglink=msys-2.0.dbg msys-2.0.dll msys-2.0.dll.new
mv msys-2.0.dll.new msys-2.0.dll     # 24.9 MB -> 3.9 MB
```

`scripts/mkpkg.sh` wraps the install tree into three pacman packages
(`msys2-runtime`, `msys2-runtime-devel`, `msys2-runtime-debug`) — see
[`INSTALL.md`](INSTALL.md). Note that a hand-written `.PKGINFO` uses the key
`conflict` (singular); `conflicts` is rejected as "unknown key".

## 6. Building the "clean" (Windows 8.1+) runtime from the same tree

The `msys2-3.6.12` branch has no build fixes, so gcc 13 + the old w32api headers
turn warnings into errors. Either skip that branch's `-Werror` by hand or pass:

```sh
SRC=.../msys2-runtime-clean BUILD=.../build-clean STAGE=.../stage-clean \
EXTRA_FLAGS="-Wno-error -Wno-narrowing" \
  sh scripts/build-msys2-runtime.sh
```

The result is byte-for-byte the official runtime apart from the compiler, and it
**will not load on Windows 7** (see VERIFICATION.md, it statically imports
`PrefetchVirtualMemory`, `RtlWaitOnAddress`, `RtlWakeAddressSingle` and
`GetSystemTimePreciseAsFileTime`).

## 7. Other pitfalls that cost time

* `core.autocrlf` — a CRLF checkout makes `configure` fail at line 14 with
  `$'\r': command not found`.
* Missing `winsup/configure` — see step 2.
* `make install` installs newlib's `libc.a`/`libm.a`/`libg.a` over the winsup
  ones; installing `winsup` again afterwards (which the script does) leaves the
  directory in the layout MSYS2 ships.
* Replacing `msys-2.0.dll` under a running shell breaks `fork()` in that shell
  with `child_copy: dll data read copy failed … Win32 error 299`. The shell
  itself keeps working, just start a new one.
* `du -sh /` inside an MSYS/Cygwin shell walks `/proc` and can hang — not a
  runtime problem.
