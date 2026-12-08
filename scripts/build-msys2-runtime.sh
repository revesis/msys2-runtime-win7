#!/bin/sh
# Build the MSYS2 runtime (msys-2.0.dll + its utilities) from a newlib-cygwin
# source tree with the MSYS2 patches applied, using a *host Cygwin* toolchain.
#
#   C:\cygwin64\bin\bash.exe -lc 'sh /cygdrive/d/c/msys2/msys2-runtime-win7/scripts/build-msys2-runtime.sh'
#
# Prerequisites
#   * a Cygwin installation with gcc/g++, binutils, make, autoconf, automake,
#     libtool, perl, bison, flex (see docs/BUILD.md)
#   * the source tree prepared and patch series applied (docs/BUILD.md, step 1-3)
#
# Run it from your build workspace, i.e. from the directory that contains the
# prepared source tree (see docs/BUILD.md).
#
# Environment
#   WS     workspace dir (default: the current directory)
#   SRC    source tree   (default $WS/msys2-runtime)
#   BUILD  build tree    (default $WS/build)
#   STAGE  install tree  (default $WS/stage)
#   JOBS   make -j value (default 8)
#   FRESH  =1 to rm -rf the build/install trees first
#   EXTRA_FLAGS  extra compiler flags, e.g. "-Wno-error -Wno-narrowing" for the
#                branch that does not carry the build fixes of the Win7 port
#   COMMIT msys2-runtime commit hash reported by `uname -v`; resolved with git
#          when unset (there is no git inside a plain C:\cygwin64)
set -e

export PATH=/usr/local/bin:/usr/bin
WS=${WS:-$PWD}
SRC=${SRC:-$WS/msys2-runtime}
BUILD=${BUILD:-$WS/build}
STAGE=${STAGE:-$WS/stage}
JOBS=${JOBS:-8}
echo "workspace : $WS"
echo "source    : $SRC"
echo "build dir : $BUILD"
echo "install   : $STAGE"

# -D__MSYS__ activates the MSYS2 specific code the patches add; the Cygwin gcc
# only predefines __CYGWIN__, while MSYS2's own gcc predefines both.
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
# implicitly link against "-lcygwin", which in this cross-host setup resolves to
# the *host* Cygwin import library and crt0.o, so those .exe files would only
# run against cygwin1.dll.  Link them against our own libmsys-2.0.a (exposed as
# libcygwin.a) and against our own crt0.o/libc.a (msys flavour, because the
# newlib in this tree is built with -D__MSYS__).
make install DESTDIR="$STAGE" tooldir=/usr
mkdir -p "$BUILD/compat"
cp -f "$STAGE/usr/lib/libmsys-2.0.a" "$BUILD/compat/libcygwin.a"
LDFLAGS_UTILS="-B$STAGE/usr/lib/ -L$BUILD/compat -L$STAGE/usr/lib"
for dir in winsup/utils winsup/cygserver; do
    ( cd "x86_64-pc-cygwin/$dir" && rm -f *.exe && make -j"$JOBS" LDFLAGS="$LDFLAGS_UTILS" )
done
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
