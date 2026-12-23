#!/bin/bash
# Sourced by the app and test builds. Both libraries are linked statically.
prepare_cmark_gfm() {
    local arches="$1" version="0.29.0.gfm.14"
    local commit="7fe8904ee31fa24b772ae565c4908b1394850de6"
    local digest="a62f5440f141e646dcd9c1d61be9662874bd6e085c70ed51e4374a9b556aecd3"
    local cache="$ROOT/build/dependencies"
    local source="$cache/cmark-gfm-$commit"
    local archive="$cache/cmark-gfm-$version.tar.gz"
    local target="$cache/cmark-$version-${arches//;/-}"
    mkdir -p "$cache"
    if [ ! -f "$source/src/cmark-gfm.h" ]; then
        if [ ! -f "$archive" ]; then
            curl -fLsS --retry 2 "https://codeload.github.com/github/cmark-gfm/tar.gz/$commit" -o "$archive.download"
            mv "$archive.download" "$archive"
        fi
        printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
        tar -xzf "$archive" -C "$cache"
    fi
    if [ ! -f "$target/installed/include/module.modulemap" ]; then
        cmake -S "$source" -B "$target" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
            -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$arches" \
            -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_INSTALL_PREFIX="$target/installed" \
            -DCMARK_TESTS=OFF -DCMARK_SHARED=OFF -DCMARK_STATIC=ON
        cmake --build "$target" --parallel
        cmake --install "$target"
        cat > "$target/installed/include/module.modulemap" <<'EOF'
module CMarkGFM [system] {
    header "cmark-gfm.h"
    header "cmark-gfm-extension_api.h"
    header "cmark-gfm-core-extensions.h"
    export *
}
EOF
    fi
    CMARK_FLAGS=(-I "$target/installed/include"
                 "$target/installed/lib/libcmark-gfm-extensions.a"
                 "$target/installed/lib/libcmark-gfm.a")
    CMARK_LICENSE="$source/COPYING"
}
