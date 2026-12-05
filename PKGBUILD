# Arch package for BambuStudio, built from a pinned upstream commit.
# Started from the AUR bambu-studio PKGBUILD (Maintainer: Leo LI <i@hardrain980.com>),
# rebuilt around a git source; see README.md for the deviations and the patches.

# The pin for pull request checks and local builds. CI builds the current upstream release
# instead: ci/pin.sh rewrites _tag, _commit, pkgver (and pkgname and pkgrel for the beta
# channel) in its own checkout at build time. When moving the pin by hand, set _commit to the
# commit the tag resolves to and the pkgver line to what pkgver() prints.
_tag=v02.09.02.62
_commit=23a33758933e712c6041e1f8f135f7d6b50004aa

pkgname=bambu-studio
pkgver=2.9.2.62.r0.g23a33758
pkgrel=2
pkgdesc="PC Software for BambuLab and other 3D printers"
arch=('x86_64')
url="https://github.com/bambulab/BambuStudio"
license=('AGPL-3.0-or-later')
depends=(
	'at-spi2-core' 'bzip2' 'cairo' 'dbus' 'ffmpeg' 'fontconfig'
	'gdk-pixbuf2' 'glib2' 'glibc' 'glu' 'glslang' 'gstreamer' 'gtk3'
	'harfbuzz' 'imath' 'libgcc' 'libglvnd' 'libice' 'libjpeg-turbo'
	'libsecret' 'libsm' 'libsoup3' 'libstdc++' 'libtiff' 'libx11' 'libxext'
	'mesa' 'pango' 'wayland' 'webkit2gtk-4.1' 'xz' 'zlib' 'zstd'
)
makedepends=('cmake' 'extra-cmake-modules' 'git' 'libxkbcommon' 'libxkbcommon-x11'
             'wayland-protocols' 'nasm' 'yasm' 'patchelf')
# '!lto' or the bundled ffmpeg build fails, see
# https://bbs.archlinux.org/viewtopic.php?id=305489
# 'debug' is off to keep the release asset small (the -debug split package is 1.4 GB).
# For crash analysis (core dumps resolving to file:line, upstream #12091) put `debug`
# back into options temporarily and build once.
options=(!lto !debug strip)
source=(
	"BambuStudio::git+https://github.com/bambulab/BambuStudio.git#commit=$_commit"
	'BambuStudio.desktop'
	'0001-src-slic3r-CMakeLists.txt-avoid-linking-to-the-depre.patch'
	'0002-deps-OpenSSL-honor-CMAKE_BUILD_PARALLEL_LEVEL.patch'
	'0003-PR12518-filament-map-out-of-bounds-writes.patch'
	'0004-PR12750-object-list-delete-after-plate-move.patch'
	'0005-PR12472-object-list-use-after-free-on-gtk.patch'
	'0006-PR12938-dbus-instance-check-object-path.patch'
	'0007-PR12303-five-gui-crash-fixes-from-orcaslicer.patch'
	'0008-deps-Boost-locale-source-group-cmake-4.5.patch'
)
# The commit hash pins the upstream source; the local files have real checksums.
sha256sums=('SKIP'
            '06137b1a4034f23fb5e55f9f291a30b28ed48c8d019982f53d182b4232d2cb41'
            'd2dfcce6ee03c8272babe23383130fd1e13f3f9db3e31e5f53f02373bfdcb35a'
            '94f095cc9e29970886a7ba7184ff8ed8dbaf520203b3337bbd00097bf5a1ef6a'
            '818c82711bdca013281a37550d9a94833bd72f372f13ebc2ee5a94ead44218c5'
            '4dcbe0dded2a9a611f343836699253039d6cf79b55dc217a847077f6f7d9652c'
            'bc8f6b492b7ca2fe27a01bf5fc742acad59cd116bd9e73dfe48ad841a42c9241'
            '7058f8ecfde89769267c70d08860b0e2cc573e5f8322bd18247cc074f26e4c25'
            '8171c3a7755267b5c83d386ecbbefb02ea8f8070db4d7ff9a749f8f900aea4c1'
            '6c7be3541842c4862c4625b035680480dab93dc33e19b1cad0748dd9b6bd72a3')

pkgver() {
	cd "$srcdir/BambuStudio"
	# v02.08.04.57-0-gf977235e -> 2.8.4.57.r0.gf977235e (upstream once used V02.00.03.54).
	# --match "$_tag": a commit can carry a second tag, and describe must count from the
	# pinned one (it fails here, before the build, if _tag is not an ancestor of _commit).
	git describe --tags --long --abbrev=8 --match "$_tag" | sed -E 's/^[vV]0?//; s/\.0([0-9])/.\1/g; s/-([0-9]+)-g/.r\1.g/'
}

prepare() {
	cd "$srcdir/BambuStudio"
	# Avoid linking the deprecated libOSMesa (from the AUR package).
	patch -Np1 < "$srcdir"/0001-src-slic3r-CMakeLists.txt-avoid-linking-to-the-depre.patch
	# deps/OpenSSL/OpenSSL.cmake calls ProcessorCount(NPROC) unconditionally. Because it
	# is pulled in via include() (shared scope, not a subdirectory), it silently
	# overwrites the NPROC that deps/CMakeLists.txt already capped via
	# $ENV{CMAKE_BUILD_PARALLEL_LEVEL}, so every dependency configured after OpenSSL
	# (wxWidgets, FREETYPE, CURL, OpenCV, Assimp, OCCT) reverts to the full hardware
	# core count. A patch, not a sed: it must fail loudly if upstream moves the code.
	patch -Np1 < "$srcdir"/0002-deps-OpenSSL-honor-CMAKE_BUILD_PARALLEL_LEVEL.patch
	# Boost 1.84 (deps) does not configure with CMake 4.5 (source_group TREE in libs/locale);
	# 0008 makes deps/Boost/Boost.cmake patch the downloaded Boost sources. Drop it once
	# upstream's deps use a Boost that configures with CMake 4.5.
	patch -Np1 < "$srcdir"/0008-deps-Boost-locale-source-group-cmake-4.5.patch
	# Open upstream PRs, not in any tag yet (drop each once a release contains it):
	# 0003 #12518 out-of-bounds writes to filament_map/filament_volume_map (our #12091);
	#      ported to 2.9.2, without the FilamentGroupUtils hunk (2.9.2 throws there itself),
	# 0004 #12750 crash deleting an object that moved to another plate,
	# 0005 #12472 use-after-free in the object list on GTK (Arrange),
	# 0006 #12938 invalid D-Bus object path, second instance SIGABRT (merged upstream
	#      2026-11-30, after v02.09.02.62: drop with the next tag),
	# 0007 #12303 five GUI crash fixes ported from OrcaSlicer.
	local p
	for p in 0003-PR12518-filament-map-out-of-bounds-writes.patch 0004-PR12750-object-list-delete-after-plate-move.patch 0005-PR12472-object-list-use-after-free-on-gtk.patch 0006-PR12938-dbus-instance-check-object-path.patch 0007-PR12303-five-gui-crash-fixes-from-orcaslicer.patch; do
		patch -Np1 < "$srcdir/$p"
	done
	mkdir -p "$srcdir"/BambuStudio_deps "$srcdir"/BambuStudio/{build,deps/build}
}

build() {
	# BBL is sticking with an old version of cmake ...
	export CMAKE_POLICY_VERSION_MINIMUM=3.5
	# GCC 15 defaults to c23, which breaks some old code ...
	export CC='gcc -std=gnu99'
	# __FILE__/assert strings otherwise embed the absolute build path into the
	# binaries ("Package contains reference to $srcdir"). Deliberately
	# -fmacro-prefix-map, not -ffile-prefix-map: makepkg's debug option already maps
	# the DWARF paths to /usr/src/debug, and that mapping must survive for gdb.
	export CFLAGS+=" -fmacro-prefix-map=$srcdir/BambuStudio=."
	export CXXFLAGS+=" -fmacro-prefix-map=$srcdir/BambuStudio=."

	cd "$srcdir/BambuStudio/deps/build"
	cmake ../ \
		-DDESTDIR="$srcdir/BambuStudio_deps" \
		-DCMAKE_BUILD_TYPE=Release \
		-DDEP_WX_GTK3=1
	# Force the outer deps superbuild to process ExternalProject_Add targets one at a
	# time (-j1). Each dependency's own build step respects CMAKE_BUILD_PARALLEL_LEVEL
	# independently (its own nested `cmake --build . -- -jN`); leaving the outer make
	# at the inherited MAKEFLAGS would run up to N*N concurrent compiles.
	make -j1

	cd "$srcdir/BambuStudio/build"
	cmake ../ \
		-DSLIC3R_STATIC=ON \
		-DSLIC3R_GTK=3 \
		-DBBL_RELEASE_TO_PUBLIC=1 \
		-DBBL_INTERNAL_TESTING=0 \
		-DCMAKE_PREFIX_PATH="$srcdir/BambuStudio_deps/usr/local" \
		-DCMAKE_INSTALL_PREFIX=/opt/BambuStudio \
		-DCMAKE_BUILD_TYPE=Release
	cmake --build . --config Release
}

package() {
	cd "$srcdir/BambuStudio/build"
	mkdir -p "$pkgdir"/usr/bin
	DESTDIR="$pkgdir" cmake --install .
	# The bundled ffmpeg libraries keep an RPATH into the build tree; the binaries all
	# live in one directory, so $ORIGIN is the correct search path for every one.
	find "$pkgdir"/opt/BambuStudio/bin -maxdepth 1 -type f \
		\( -name '*.so*' -o -name 'bambu-studio' \) \
		-exec patchelf --set-rpath '$ORIGIN' {} +
	ln -sf /opt/BambuStudio/bin/bambu-studio "$pkgdir"/usr/bin/bambu-studio
	install -Dm0644 "$srcdir"/BambuStudio.desktop "$pkgdir"/usr/share/applications/BambuStudio.desktop
	install -Dm0644 "$srcdir"/BambuStudio/LICENSE "$pkgdir"/usr/share/licenses/BambuStudio/LICENSE
	for px in 32 128 192; do
		install -Dm0644 "$srcdir"/BambuStudio/resources/images/BambuStudio_${px}px.png \
			"$pkgdir"/usr/share/icons/hicolor/${px}x${px}/apps/BambuStudio.png
	done
	install -Dm0644 "$srcdir"/BambuStudio/resources/images/BambuStudio.svg \
		"$pkgdir"/usr/share/icons/hicolor/scalable/apps/BambuStudio.svg
}
