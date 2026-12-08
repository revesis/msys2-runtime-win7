# Licensing

This repository contains patch series for the MSYS2 runtime / Cygwin `winsup`
sources plus some tooling and documentation. The terms follow the upstream files
the patches touch. Upstream's `winsup/CYGWIN_LICENSE` says:

> Unless stated otherwise, the sources under the cygwin subdirectory, as well as
> the sources under the cygserver subdirectory linked into the Cygwin DLL, are
> licensed under the Lesser Gnu Public License, version 3 or (at your option) any
> later version (LGPLv3+). See the COPYING.LIB file for the exact wording of that
> license.
>
> Unless stated otherwise, the sources under the cygserver subdir not linked into
> the Cygwin DLL, as well as the sources under the lsaauth and the utils
> subdirectories are licensed under the Gnu Public License, version 3 or (at your
> option) any later version (GPLv3+). See the COPYING file for the exact wording
> of that license.
>
> Parts of the sources in any subdirectory are licensed using a BSD-like
> license. The affected source files contain explicit copyright notices to that
> effect.

The MSYS2 patches (patch 0001) are the work of the MSYS2 contributors; the
MSYS2 `msys2-runtime` package itself declares `GPL-3.0-or-later`.

## What is covered by which license

| Path | License |
| --- | --- |
| `patches/0001-*.patch`, `patches/0002-*.patch`, hunks in `winsup/cygwin/**` | **LGPL-3.0-or-later** (inherited from the patched sources) |
| same patches, hunks in `winsup/utils/*`, `winsup/cygserver/*` | **GPL-3.0-or-later** (inherited from those files) |
| `scripts/*`, `docs/*`, `README.md`, `LICENSE-NOTES.md` | **GPL-3.0-or-later** (original work) |
| release asset `msys2-runtime-3.6.12-win7-src.tar.gz` | the upstream tree shipped as-is — see its `COPYING`, `COPYING.LIB`, `COPYING.NEWLIB` |
| release asset `msys-2.0.dll`, `msys-2.0.dbg`, `libmsys-2.0.a` | GPL-3.0-or-later / LGPL-3.0-or-later mix as above; the corresponding source is the source tarball |

License texts:

* [`LICENSE`](LICENSE) — GNU Lesser General Public License v3.0, identical to
  upstream `winsup/COPYING.LIB`.
* [`LICENSE.GPL`](LICENSE.GPL) — GNU General Public License v3.0, identical to
  upstream `winsup/COPYING`.
* [`COPYING.CYGWIN`](COPYING.CYGWIN) — upstream `winsup/CYGWIN_LICENSE`, quoted
  above.

LGPL-3.0 incorporates GPL-3.0 by reference, which is why both texts are shipped.
