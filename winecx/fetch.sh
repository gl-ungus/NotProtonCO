#!/bin/sh
# Downloads everything the open source CrossOver Wine is built from. Every file is pinned by
# hash, and one that is already here is not downloaded again.
#
#   ./fetch.sh   download and unpack into build/winecx
#
# The Wine source is CodeWeavers' own release of CrossOver's. The x86_64 libraries come from
# the WineHQ macOS package, as Homebrew no longer has x86_64 bottles for most of them.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
WORK="${WORK:-$repo/build/winecx}"
downloads="$WORK/downloads"

CX_VERSION=26.3.0
CX_SHA256=ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872
WINEHQ_VERSION=11.23
WINEHQ_SHA256=65b8b5c9a3efce2c9048e3f1210d2e16800266fd641b4ed608a74332fad23a40
# Headers only. It has to be the version the WineHQ package carries.
GST_VERSION=1.28.1
GST_SHA256=df167b41559afbcd743276c6b068cba2ada8f5b69eb68095415a7a5a7515e52c
SDL_VERSION=2.32.10
SDL_SHA256=5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
# The version dlls/mscoree asks for. Without it every new prefix stops on an install prompt.
MONO_VERSION=10.4.1
MONO_SHA256=a16606ef0724202e6a6848ece6e0cbba64d11e2f11aefe744af1d93c6d9f99bb
DXMT_VERSION=0.81
DXMT_SHA256=476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3
DXVK_VERSION=v1.10.3-20230507-repack
DXVK_SHA256=810b1e5caf8ce975b784fae866a130ad23fa0ea233b0e5609cbc4a45f3ef6f00

die() { echo "error: $*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

fetch() {
    file="$downloads/$1"; want="$2"; url="$3"
    if [ -f "$file" ] && [ "$(sha "$file")" = "$want" ]; then return 0; fi
    echo "==> downloading $1"
    curl -fL --retry 3 --progress-bar -o "$file.part" "$url"
    got="$(sha "$file.part")"
    [ "$got" = "$want" ] || die "$url hashes $got, expected $want"
    mv -f "$file.part" "$file"
}

# Unpacks into a fresh folder and renames it into place, so one that exists is complete.
# The name carries the version, so a new pin unpacks again.
unpack() {
    target="$WORK/$1"; shift
    [ ! -d "$target" ] || return 0
    echo "==> unpacking ${target##*/}"
    rm -rf "$target.new"
    mkdir -p "$target.new"
    "$@" "$target.new"
    mv "$target.new" "$target"
}

mkdir -p "$downloads"
fetch "crossover-sources-$CX_VERSION.tar.gz" "$CX_SHA256" \
    "https://media.codeweavers.com/pub/crossover/source/crossover-sources-$CX_VERSION.tar.gz"
fetch "wine-devel-$WINEHQ_VERSION-macos-x64.tar.xz" "$WINEHQ_SHA256" \
    "https://github.com/Gcenx/macOS_Wine_builds/releases/download/$WINEHQ_VERSION/wine-devel-$WINEHQ_VERSION-macos-x64.tar.xz"
fetch "gstreamer-1.0-devel-$GST_VERSION-universal.pkg" "$GST_SHA256" \
    "https://gstreamer.freedesktop.org/data/pkg/osx/$GST_VERSION/gstreamer-1.0-devel-$GST_VERSION-universal.pkg"
fetch "SDL2-$SDL_VERSION.tar.gz" "$SDL_SHA256" \
    "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL2-$SDL_VERSION.tar.gz"
fetch "wine-mono-$MONO_VERSION-x86.tar.xz" "$MONO_SHA256" \
    "https://dl.winehq.org/wine/wine-mono/$MONO_VERSION/wine-mono-$MONO_VERSION-x86.tar.xz"
fetch "dxmt-v$DXMT_VERSION.tar.gz" "$DXMT_SHA256" \
    "https://github.com/3Shain/dxmt/releases/download/v$DXMT_VERSION/dxmt-v$DXMT_VERSION.tar.gz"
fetch "dxvk-macOS-async-$DXVK_VERSION-builtin.tar.gz" "$DXVK_SHA256" \
    "https://github.com/Gcenx/DXVK-macOS/releases/download/$DXVK_VERSION/dxvk-macOS-async-$DXVK_VERSION-builtin.tar.gz"

unpack_source() {
    tar -xzf "$downloads/crossover-sources-$CX_VERSION.tar.gz" -C "$1" --strip-components 1 \
        sources/wine sources/freetype/include sources/freetype/LICENSE.TXT sources/gnutls/gnutls
    for patch in "$here"/*.patch; do
        echo "==> applying ${patch##*/}"
        patch -d "$1/wine" -p1 -s < "$patch"
    done
}
unpack_libs() {
    tar -xJf "$downloads/wine-devel-$WINEHQ_VERSION-macos-x64.tar.xz" -C "$1" --strip-components 4 \
        --exclude '*/lib/wine' --exclude '*/share/wine/mono' \
        "Wine Devel.app/Contents/Resources/wine/lib" "Wine Devel.app/Contents/Resources/wine/share/wine/gecko"
}
unpack_headers() {
    mkdir -p "$1/gst" "$1/sdl"
    "$here/pkg-headers.py" "$downloads/gstreamer-1.0-devel-$GST_VERSION-universal.pkg" "$1/gst" \
        "base-system-1.0-devel-$GST_VERSION-universal.pkg" \
        "gstreamer-1.0-core-devel-$GST_VERSION-universal.pkg"
    tar -xzf "$downloads/SDL2-$SDL_VERSION.tar.gz" -C "$1/sdl" --strip-components 2 \
        "SDL2-$SDL_VERSION/include"
}
unpack_mono() { tar -xJf "$downloads/wine-mono-$MONO_VERSION-x86.tar.xz" -C "$1"; }
unpack_dxmt() { tar -xzf "$downloads/dxmt-v$DXMT_VERSION.tar.gz" -C "$1" --strip-components 1; }
unpack_dxvk() { tar -xzf "$downloads/dxvk-macOS-async-$DXVK_VERSION-builtin.tar.gz" -C "$1" --strip-components 1; }

# The patches are part of the name so that editing one brings a clean tree.
patches="$(cat "$here"/*.patch | shasum -a 256 | cut -c1-8)"
unpack "source-$CX_VERSION-$patches" unpack_source
unpack "libs-$WINEHQ_VERSION" unpack_libs
unpack "headers-$GST_VERSION-$SDL_VERSION" unpack_headers
unpack "mono-$MONO_VERSION" unpack_mono
unpack "dxmt-$DXMT_VERSION" unpack_dxmt
unpack "dxvk-$DXVK_VERSION" unpack_dxvk

# build.sh reads where everything landed from here.
cat > "$WORK/paths" <<PATHS
CX_VERSION="$CX_VERSION"
CX_SOURCE="$WORK/source-$CX_VERSION-$patches"
CX_LIBS="$WORK/libs-$WINEHQ_VERSION"
CX_HEADERS="$WORK/headers-$GST_VERSION-$SDL_VERSION"
CX_MONO="$WORK/mono-$MONO_VERSION"
CX_DXMT="$WORK/dxmt-$DXMT_VERSION"
CX_DXVK="$WORK/dxvk-$DXVK_VERSION"
CX_BUILD="$WORK/build-$CX_VERSION-$patches"
PATHS
