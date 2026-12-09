#!/bin/sh
# Build msys2-runtime from /d/c/msys2/msys2-runtime with the Cygwin toolchain
# in C:\cygwin64 (run it with the Cygwin bash, e.g.
#   /c/cygwin64/bin/bash.exe -lc 'sh /cygdrive/d/c/msys2/build-msys2-runtime.sh'
# ).
#
# Environment:
#   SRC    source tree   (default /cygdrive/d/c/msys2/msys2-runtime)
#   BUILD  build tree    (default /cygdrive/d/c/msys2/build)
#   STAGE  install tree  (default /cygdrive/d/c/msys2/stage)
#   JOBS   make -j value (default 8)
#   FRESH  =1 to rm -rf the build tree first
#   EXTRA_FLAGS extra compiler flags (e.g. "-Wno-error" for the branch without
#          the build fixes)
#   COMMIT msys2-runtime commit hash reported by `uname -v`; resolved with the
#          Windows git when unset (there is no git inside C:\cygwin64)
set -e

export PATH=/usr/local/bin:/usr/bin
SRC=${SRC:-/cygdrive/d/c/msys2/msys2-runtime}
BUILD=${BUILD:-/cygdrive/d/c/msys2/build}
STAGE=${STAGE:-/cygdrive/d/c/msys2/stage}
JOBS=${JOBS:-8}

# -D__MSYS__ activates the MSYS2 specific code the patches add; the Cygwin gcc
# only predefines __CYGWIN__, while MSYS2's gcc predefines both.
FLAGS="-O2 -pipe -ggdb -D__MSYS__ -DCYGPORT_RELEASE_INFO=3.6.12 $EXTRA_FLAGS"

if [ -z "$COMMIT" ] && command -v git >/dev/null 2>&1; then
    COMMIT=$(git -C "$SRC" rev-parse HEAD)
fi

if [ "$FRESH" = 1 ]; then
    rm -rf "$BUILD" "$STAGE"
fi
mkdir -p "$BUILD"
cd "$BUILD"

CFLAGS="$FLAGS" CXXFLAGS="$FLAGS" "$SRC/configure" \
    --prefix=/usr --exec-prefix=/usr \
    --sysconfdir=/etc --localstatedir=/var \
    --build=x86_64-pc-cygwin --host=x86_64-pc-cygwin --target=x86_64-pc-cygwin \
    --disable-doc --disable-dumper --with-cross-bootstrap \
    ${COMMIT:+--with-msys2-runtime-commit="$COMMIT"} \
    "$@"

make -j"$JOBS"

# The DLL itself is fine, but the runtime utilities (cygpath, ps, mount, ...)
# implicitely link against "-lcygwin", which in this cross-host setup resolves
# to the *host* Cygwin import library and crt0.o -> those .exe files would only
# run under cygwin1.dll.  Build them against our own libmsys-2.0.a (exposed as
# libcygwin.a) and against our own crt0.o/libc.a (msys flavour, because the
# newlib here is built with -D__MSYS__).
make install DESTDIR="$STAGE" tooldir=/usr
mkdir -p "$BUILD/compat"
cp -f "$STAGE/usr/lib/libmsys-2.0.a" "$BUILD/compat/libcygwin.a"
LDFLAGS_UTILS="-B$STAGE/usr/lib/ -L$BUILD/compat -L$STAGE/usr/lib"
for dir in winsup/utils winsup/cygserver; do
    ( cd "x86_64-pc-cygwin/$dir" && rm -f *.exe && make -j"$JOBS" LDFLAGS="$LDFLAGS_UTILS" )
done
# --- cygwin-console-helper.exe -------------------------------------------
# The runtime uses this tiny native helper (winsup/utils/mingw) to create an
# *invisible* console when a GUI process (mintty, Explorer, a shortcut) starts
# an application that needs one.  Without it console.cc falls back to
# AllocConsole() and a black console window pops up on Windows 7/8.
# It must be a MinGW (native Windows) program - it must NOT link msys-2.0.dll -
# and it must be built from the same source tree as the runtime (3.6 added the
# "StdHandles=" pseudo-console hand-over mode).
MINGW_CC=${MINGW_CC:-}
if [ -z "$MINGW_CC" ]; then
    for c in x86_64-w64-mingw32-gcc \
             /cygdrive/c/mingw64/bin/x86_64-w64-mingw32-gcc.exe \
             /cygdrive/c/msys64/mingw64/bin/x86_64-w64-mingw32-gcc.exe \
             /c/mingw64/bin/x86_64-w64-mingw32-gcc.exe; do
        command -v "$c" >/dev/null 2>&1 && { MINGW_CC=$c; break; }
    done
fi
if [ -n "$MINGW_CC" ]; then
    helper_tmp=$(mktemp -d)
    cp "$SRC/winsup/utils/mingw/cygwin-console-helper.cc" "$helper_tmp/"
    ( cd "$helper_tmp" && "$MINGW_CC" -O2 -static -s -o helper.exe \
          cygwin-console-helper.cc )
    install -m 755 "$helper_tmp/helper.exe" "$STAGE/usr/bin/cygwin-console-helper.exe"
    rm -rf "$helper_tmp"
    echo "--- built cygwin-console-helper.exe with $MINGW_CC"
else
    echo "WARNING: no x86_64-w64-mingw32-gcc found - cygwin-console-helper.exe NOT built,"
    echo "         console windows started from GUI apps will be visible (Windows 7/8 bug)"
fi

make install DESTDIR="$STAGE" tooldir=/usr

echo "--- checking that no runtime program links against cygwin1.dll"
bad=""
for f in "$STAGE"/usr/bin/*.exe "$STAGE"/usr/sbin/*.exe; do
    if objdump -p "$f" | grep -q 'DLL Name: cygwin1.dll'; then
        bad="$bad $(basename "$f")"
    fi
done
if [ -n "$bad" ]; then
    echo "FAILED, still linked against cygwin1.dll:$bad"
    exit 1
fi
echo "OK: all runtime utilities import msys-2.0.dll"

echo "--- checking cygwin-console-helper.exe"
helper="$STAGE/usr/bin/cygwin-console-helper.exe"
if [ ! -x "$helper" ]; then
    echo "FAILED: $helper is missing"
    exit 1
fi
objdump -p "$helper" | grep -q 'Subsystem.*(Windows CUI)' ||
    { echo "FAILED: helper is not a CUI program"; exit 1; }
if objdump -p "$helper" | grep -q 'DLL Name: msys-2.0.dll'; then
    echo "FAILED: helper links against msys-2.0.dll"
    exit 1
fi
strings "$helper" | grep -q 'StdHandles=' ||
    echo "WARNING: helper lacks the 3.6 pseudo-console hand-over mode"
echo "OK: helper is a native CUI program ($(stat -c %s "$helper") bytes)"
