#!/usr/bin/env bash
# dav1d, the AV1 decoder of phreox-media, as a static library with a pkg-config file, for the builds that have no package of it (Windows, macOS). The crate that uses
# it (dav1d-sys) asks pkg-config for it; with SYSTEM_DEPS_DAV1D_LINK=static the decoder is part of the executable, so the app needs no library next to it.
#
#   scripts/build-dav1d.sh <prefix>      then:  PKG_CONFIG_PATH=<prefix>/lib/pkgconfig  SYSTEM_DEPS_DAV1D_LINK=static
#
# Needs meson, ninja and a C compiler (on Windows the one of Visual Studio, in the environment of its developer prompt); on x86 also nasm.
set -euo pipefail

VERSION="1.5.5"
SOURCES=(
    "https://github.com/videolan/dav1d/archive/refs/tags/${VERSION}.tar.gz|76ad07ab121d68407b64a6f50f540c90ca0b066d178bdc9adbea14acf4ce25a9|dav1d.tar.gz"
    "https://download.videolan.org/pub/videolan/dav1d/${VERSION}/dav1d-${VERSION}.tar.xz|ca96b1d0ba3f01f55de7231d775892b64994ba061aaeeaaa4f662a390b3abf9e|dav1d.tar.xz"
    "https://downloads.videolan.org/pub/videolan/dav1d/${VERSION}/dav1d-${VERSION}.tar.xz|ca96b1d0ba3f01f55de7231d775892b64994ba061aaeeaaa4f662a390b3abf9e|dav1d.tar.xz"
)

prefix="${1:?usage: build-dav1d.sh <prefix>}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python="$(command -v python3 || command -v python)"

# A path that the compiler of the platform understands (C:/... on Windows, the same everywhere else).
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

verify_sha256() {
    local expected="$1"
    local file="$2"
    if command -v sha256sum >/dev/null; then
        echo "${expected}  ${file}" | sha256sum -c -
    else
        echo "${expected}  ${file}" | shasum -a 256 -c -
    fi
}

# Try official mirrors in order; every mirror is verified against its pinned SHA-256.
archive=""
for entry in "${SOURCES[@]}"; do
    IFS='|' read -r url expected filename <<<"$entry"
    candidate="$work/$filename"
    if curl -fsSL --retry 3 --retry-delay 3 --retry-all-errors --retry-connrefused --connect-timeout 20 -o "$candidate" "$url"; then
        if verify_sha256 "$expected" "$candidate"; then
            archive="$candidate"
            break
        fi
        rm -f "$candidate"
    fi
done

if [[ -z "$archive" ]]; then
    echo "Failed to download and verify dav1d ${VERSION} from all mirrors." >&2
    exit 1
fi

# Python unpacks .tar.gz and .tar.xz on every platform; the tar of a Windows runner may not.
"$python" -c "import sys, tarfile; tarfile.open(sys.argv[1]).extractall(sys.argv[2])" "$(native "$archive")" "$(native "$work")"

cd "$work/dav1d-$VERSION"
# On Windows the library is built with the static C runtime, the same one the app is linked with (its .cargo config says +crt-static).
# Without it meson uses the DLL runtime and the link of the executable fails (unresolved __imp__aligned_malloc).
vscrt=()
if command -v cygpath >/dev/null; then vscrt=(-Db_vscrt=mt); fi
meson setup build --prefix "$(native "$prefix")" --libdir lib --buildtype release --default-library static "${vscrt[@]}" \
    -Denable_tools=false -Denable_tests=false -Denable_examples=false -Denable_docs=false
ninja -C build install

echo "dav1d $VERSION in $prefix"
ls "$prefix/lib" "$prefix/lib/pkgconfig"
