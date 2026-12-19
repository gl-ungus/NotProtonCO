#!/bin/sh
# Builds CrossOver's Wine from the source CodeWeavers publishes, as an app NotProton can set
# up in place of CrossOver. Nothing in it comes from a CrossOver install.
#
#   ./build.sh             build out/WineCX.app
#   ./build.sh --install   also put it in ~/Applications, where NotProton looks
#
# The app has the folder layout CrossOver has, so the rest of NotProton treats it the same.
# What CrossOver has and this does not is D3DMetal, which is Apple's and is not open source.
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
WORK="${WORK:-$repo/build/winecx}"
OUT="${OUT:-$repo/out}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
MIN_VER="${MIN_VER:-15.0}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
export WORK

install=0
case "${1:-}" in
    "") ;;
    --install) install=1 ;;
    *) echo "usage: $0 [--install]" >&2; exit 2 ;;
esac

die() { echo "error: $*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The bison macOS ships is too old for Wine.
PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/flex/bin:/opt/homebrew/bin:$PATH"
export PATH
# Search paths from the shell would let the host's arm64 libraries into the build.
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH PKG_CONFIG_PATH \
    CFLAGS CPPFLAGS CXXFLAGS LDFLAGS

missing=""
for tool in make bison flex i686-w64-mingw32-gcc x86_64-w64-mingw32-gcc; do
    command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
[ -z "$missing" ] || die "missing tools:$missing (brew install mingw-w64 bison flex)"
arch -x86_64 /usr/bin/true 2>/dev/null || die "Rosetta is needed (softwareupdate --install-rosetta)"

"$here/fetch.sh"
# shellcheck disable=SC1091 # written by fetch.sh
. "$WORK/paths"

lib="$CX_LIBS/lib"
gst="$CX_HEADERS/gst"
include="$CX_BUILD/include-deps"

if [ ! -f "$CX_BUILD/Makefile" ]; then
    echo "==> configuring"
    mkdir -p "$include/gnutls"
    cp "$CX_SOURCE"/gnutls/gnutls/lib/includes/gnutls/*.h "$include/gnutls/"
    sed -e 's/@VERSION@/3.8.3/; s/@MAJOR_VERSION@/3/; s/@MINOR_VERSION@/8/; s/@PATCH_VERSION@/3/' \
        -e 's/@NUMBER_VERSION@/0x030803/; s/@DEFINE_IOVEC_T@/#include <sys\/uio.h>\ntypedef struct iovec giovec_t;/' \
        "$CX_SOURCE/gnutls/gnutls/lib/includes/gnutls/gnutls.h.in" > "$include/gnutls/gnutls.h"
    ! grep -n '@[A-Z_]*@' "$include/gnutls/gnutls.h" || die "gnutls.h has a placeholder this script does not fill in"

    # Wine's unix libraries sit in lib/wine/x86_64-unix and look for these two folders up.
    # PKG_CONFIG=false as anything pkg-config knows about here is arm64. The names are given
    # because these libraries call themselves by file name alone, which configure can't parse.
    # libvulkan is left out so that Wine goes straight to MoltenVK, as it does in CrossOver.
    (cd "$CX_BUILD" && "$CX_SOURCE/wine/configure" \
        --host=x86_64-apple-darwin --prefix=/winecx --enable-archs=i386,x86_64 --disable-tests \
        --without-x --without-ffmpeg --without-dbus --without-fontconfig --without-gphoto \
        --without-krb5 --without-gssapi --without-sane --without-usb --without-v4l2 --without-pcsclite \
        --without-inotify --without-pcap --without-gettextpo \
        --with-freetype --with-gnutls --with-gstreamer --with-sdl --with-vulkan --with-coreaudio --with-mingw \
        PKG_CONFIG=false \
        ac_cv_lib_soname_freetype=libfreetype.dylib ac_cv_lib_soname_gnutls=libgnutls.dylib \
        ac_cv_lib_soname_SDL2=libSDL2.dylib ac_cv_lib_soname_vulkan= ac_cv_lib_soname_MoltenVK=libMoltenVK.dylib \
        CC="clang -arch x86_64" CXX="clang++ -arch x86_64" \
        CFLAGS="-O2 -mmacosx-version-min=$MIN_VER" CROSSCFLAGS="-O2" \
        LDFLAGS="-L$lib -Wl,-rpath,@loader_path/../../ -Wl,-headerpad_max_install_names -mmacosx-version-min=$MIN_VER" \
        FREETYPE_CFLAGS="-I$CX_SOURCE/freetype/include" FREETYPE_LIBS="-lfreetype" \
        GNUTLS_CFLAGS="-I$include" GNUTLS_LIBS="-lgnutls" \
        SDL2_CFLAGS="-I$CX_HEADERS/sdl" SDL2_LIBS="-lSDL2" \
        GSTREAMER_CFLAGS="-I$gst/include/gstreamer-1.0 -I$gst/include/glib-2.0 -I$gst/lib/glib-2.0/include" \
        GSTREAMER_LIBS="-L$lib/GStreamer.framework/Libraries -Wl,-rpath,@loader_path/../../GStreamer.framework/Libraries -lgstvideo-1.0 -lgstaudio-1.0 -lgsttag-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0" \
        > configure.log 2>&1) || { rm -f "$CX_BUILD/Makefile"; tail -20 "$CX_BUILD/configure.log" >&2; die "configure failed"; }
    for so in freetype gnutls SDL2 MoltenVK; do
        grep -q "^#define SONAME_LIB.* \"lib$so.dylib\"" "$CX_BUILD/include/config.h" ||
            { mv "$CX_BUILD/Makefile" "$CX_BUILD/Makefile.bad"; die "configure did not find lib$so, see $CX_BUILD/config.log"; }
    done
fi

# Wine's font tool runs during the build and looks for freetype in here.
ln -sf "$lib"/*.dylib "$CX_BUILD/"

echo "==> building with $JOBS jobs, log in $CX_BUILD/make.log"
make -C "$CX_BUILD" -j "$JOBS" > "$CX_BUILD/make.log" 2>&1 ||
    { grep -nE 'error:|\*\*\* ' "$CX_BUILD/make.log" | head -20 >&2; die "the build failed"; }

echo "==> putting the app together"
stage="$CX_BUILD/stage"
rm -rf "$stage"
make -C "$CX_BUILD" install-lib DESTDIR="$stage" > "$CX_BUILD/install.log" 2>&1 ||
    { tail -20 "$CX_BUILD/install.log" >&2; die "make install-lib failed"; }

app="$OUT/WineCX.app"
new="$OUT/.WineCX.app.new"
root="$new/Contents/SharedSupport/CrossOver"
rm -rf "$new"
mkdir -p "$root/share/wine" "$root/share/winecx/licenses" "$root/lib/dxmt" "$new/Contents/MacOS"
cp -cR "$stage/winecx/bin" "$stage/winecx/lib" "$root/"
cp -cR "$stage/winecx/share/wine" "$root/share/"
cp -cR "$lib"/*.dylib "$lib/GStreamer.framework" "$root/lib/"
cp -cR "$CX_LIBS/share/wine/gecko" "$root/share/wine/gecko"
cp -cR "$CX_MONO" "$root/share/wine/mono"
# The same folders CrossOver keeps its backends in, so a runner variant can replace them.
for arch in x86_64-unix x86_64-windows i386-windows; do
    cp -cR "$CX_DXMT/$arch" "$root/lib/dxmt/$arch"
done
cp -cR "$CX_DXVK" "$root/lib/dxvk"
# DXMT's d3d11 imports winemetal, which a prefix only has if Wine finds it among its own.
for arch in x86_64-windows i386-windows; do
    cp "$CX_DXMT/$arch/winemetal.dll" "$root/lib/wine/$arch/"
done
cp "$CX_DXMT/x86_64-unix/winemetal.so" "$root/lib/wine/x86_64-unix/"
cp "$CX_SOURCE/wine/COPYING.LIB" "$CX_SOURCE/wine/LICENSE" "$root/share/winecx/licenses/"
cp "$CX_SOURCE/freetype/LICENSE.TXT" "$root/share/winecx/licenses/freetype.txt"

loader="$root/lib/wine/x86_64-unix/wine"
for need in "$loader" "$root/bin/wineserver" "$root/share/wine/wine.inf" \
    "$root/lib/wine/x86_64-unix/ntdll.so" "$root/lib/wine/x86_64-unix/winemac.so" \
    "$root/lib/wine/x86_64-unix/winegstreamer.so" "$root/lib/wine/x86_64-unix/winevulkan.so" \
    "$root/lib/wine/x86_64-windows/ntdll.dll" "$root/lib/wine/i386-windows/ntdll.dll" \
    "$root/lib/dxmt/x86_64-windows/d3d11.dll" "$root/lib/dxvk/x86_64-windows/d3d11.dll"; do
    [ -f "$need" ] || die "the build has no ${need#"$root"/}"
done

# Wine's windows have a clear background, and macOS draws no titlebar over one in a program
# built with the macOS 26 SDK or later. The loader is the program, so only it needs this.
vtool -set-build-version macos "$MIN_VER" 15.5 -replace -output "$loader.new" "$loader" 2>/dev/null &&
    mv "$loader.new" "$loader" || die "could not set the loader's SDK version"
[ "$(otool -l "$loader" | awk '$1 == "sdk" { print $2 }')" = 15.5 ] || die "the loader has the wrong SDK version"

# NotProton injects the overlay through DYLD_INSERT_LIBRARIES, which takes an entitlement.
for binary in "$loader" "$root/bin/wineserver"; do
    codesign -f -s - --options runtime --entitlements "$here/entitlements.plist" "$binary" 2>/dev/null ||
        die "could not sign ${binary#"$root"/}"
done

cat > "$new/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>WineCX</string>
	<key>CFBundleIdentifier</key>
	<string>com.notproton.winecx</string>
	<key>CFBundleName</key>
	<string>WineCX</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${CX_VERSION%.0}</string>
	<key>CFBundleVersion</key>
	<string>$CX_VERSION</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MIN_VER</string>
	<key>LSUIElement</key>
	<true/>
</dict>
</plist>
PLIST
# NotProton runs its own copy. This is only here to try the build from a terminal.
cat > "$new/Contents/MacOS/WineCX" <<'RUN'
#!/bin/sh
root="$(cd "$(dirname "$0")/../SharedSupport/CrossOver" && pwd)"
exec "$root/lib/wine/x86_64-unix/wine" "$@"
RUN
chmod +x "$new/Contents/MacOS/WineCX"

# These binaries are different on every machine, so NotProton reads the hashes from here. It
# has to come after signing, which changes the loader.
cat > "$root/share/winecx/build.json" <<JSON
{
  "build": "$CX_VERSION-winecx",
  "loader": "$(sha "$loader")",
  "ntdll": {
    "x86_64-windows": "$(sha "$root/lib/wine/x86_64-windows/ntdll.dll")",
    "i386-windows": "$(sha "$root/lib/wine/i386-windows/ntdll.dll")"
  }
}
JSON

rm -rf "$app"
mv "$new" "$app"
echo "==> built $app  $(du -sh "$app" | cut -f1 | tr -d ' ')"

if [ "$install" -eq 0 ]; then
    echo "==> not installing, pass --install to put it in $INSTALL_DIR"
    exit 0
fi
mkdir -p "$INSTALL_DIR"
rm -rf "$INSTALL_DIR/.WineCX.app.new"
cp -cR "$app" "$INSTALL_DIR/.WineCX.app.new"
rm -rf "$INSTALL_DIR/WineCX.app"
mv "$INSTALL_DIR/.WineCX.app.new" "$INSTALL_DIR/WineCX.app"
echo "==> installed $INSTALL_DIR/WineCX.app, now set it up in NotProton"
