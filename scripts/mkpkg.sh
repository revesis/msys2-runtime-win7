set -e
# Turn the installed tree of a hand-built MSYS2 runtime into pacman packages:
#   msys2-runtime, msys2-runtime-devel, msys2-runtime-debug
#
#   C:\cygwin64\bin\bash.exe -lc 'sh /cygdrive/d/c/msys2/msys2-runtime-win7/scripts/mkpkg.sh'
#
# Run it from your build workspace, i.e. from the directory that contains the
# stage/ and dist/ trees (see docs/BUILD.md).
#
# Environment
#   WS       workspace dir (default: the current directory)
#   STAGE    tree produced by `make install DESTDIR=...`  (default $WS/stage)
#   DIST     directory with the stripped msys-2.0.dll     (default $WS/dist/msys2-runtime-3.6.12-win7)
#   VERSION  pkgver                                       (default 3.6.12)
#   REL      pkgrel                                       (default 1)
#   W        output dir                                   (default $WS/localpkg)
#
# Install with:  pacman -U --overwrite '*' localpkg/*.pkg.tar.zst
WS=${WS:-$PWD}
STAGE=${STAGE:-$WS/stage}
DIST=${DIST:-$WS/dist/msys2-runtime-3.6.12-win7}
VERSION=${VERSION:-3.6.12}
REL=${REL:-1}
W=${W:-$WS/localpkg}
PKGVER="$VERSION-$REL"
rm -rf "$W"; mkdir -p "$W"
now=$(date +%s)

pkgver_line() { echo "pkgver = $PKGVER"; }
baseline() {   # $1=pkgname $2=pkgdesc $3=dir
  {
    echo "pkgname = $1"
    echo "pkgbase = msys2-runtime"
    pkgver_line
    echo "pkgdesc = $2"
    echo "url = https://github.com/MSYS2/MSYS2-packages"
    echo "builddate = $now"
    echo "packager = msys2-runtime-win7 (hand built)"
    echo "size = $(du -sb "$3" | awk '{print $1}')"
    echo "arch = x86_64"
    echo "license = GPL-3.0-or-later"
  } > "$3/.PKGINFO"
}

# ---- msys2-runtime -------------------------------------------------------
d=$W/msys2-runtime
mkdir -p "$d/usr/bin" "$d/usr/sbin" "$d/usr/share"
cp "$STAGE"/usr/bin/*.exe "$d/usr/bin/"
cp "$STAGE"/usr/bin/cygserver-config "$d/usr/bin/"
cp "$DIST"/usr/bin/msys-2.0.dll "$d/usr/bin/"
cp "$STAGE"/usr/sbin/* "$d/usr/sbin/"
cp -a "$STAGE"/usr/share/* "$d/usr/share/"
baseline msys2-runtime "Cygwin POSIX emulation engine (MSYS2 3.6, Windows 7/8 port)" "$d"
{ echo "conflict = msys2-runtime-3.6"; echo "replaces = msys2-runtime-3.6"; } >> "$d/.PKGINFO"

# ---- msys2-runtime-devel -------------------------------------------------
e=$W/msys2-runtime-devel
mkdir -p "$e/usr/lib" "$e/usr/include"
cp -a "$STAGE"/usr/lib/* "$e/usr/lib/"
cp -a "$STAGE"/usr/include/* "$e/usr/include/"
ln -sf libmsys-2.0.a "$e/usr/lib/libcygwin.a"
baseline msys2-runtime-devel "MSYS2 headers and libraries (Windows 7/8 port)" "$e"
{ echo "depend = msys2-runtime"; echo "conflict = msys2-runtime-3.6-devel";
  echo "replaces = msys2-runtime-3.6-devel"; } >> "$e/.PKGINFO"

# ---- msys2-runtime-debug -------------------------------------------------
f=$W/msys2-runtime-debug
mkdir -p "$f/usr/bin"
cp "$DIST"/usr/bin/msys-2.0.dbg "$f/usr/bin/"
baseline msys2-runtime-debug "Debug information for the MSYS2 runtime (Windows 7/8 port)" "$f"
{ echo "depend = msys2-runtime"; echo "conflict = msys2-runtime-3.6-debug";
  echo "replaces = msys2-runtime-3.6-debug"; } >> "$f/.PKGINFO"

for p in msys2-runtime msys2-runtime-devel msys2-runtime-debug; do
    ( cd "$W/$p" && tar --zstd -cf "../$p-$PKGVER-x86_64.pkg.tar.zst" .PKGINFO usr )
done
ls -la "$W"/*.pkg.tar.zst
