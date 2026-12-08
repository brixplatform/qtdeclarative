#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
set -euo pipefail
# build.sh [--no-tests] [BUILD_DIR]
# --no-tests builds only the server: packagers (Brix's installer) need the
# executable, and the regression suites need Python and the Qt test modules.
tests=ON
if [[ "${1:-}" == --no-tests ]]; then tests=OFF; shift; fi
repo=$(cd "$(dirname "$0")/.." && pwd)
build=${1:-"$repo/build-brix"}
mkdir -p "$build"
build=$(realpath "$build")
qtpaths=${QTPATHS:-/usr/lib/qt6/bin/qtpaths}
qt_libs=$("$qtpaths" --query QT_INSTALL_LIBS)
extra=()
if [[ ! -f "$qt_libs/cmake/Qt6LanguageServerPrivate/Qt6LanguageServerPrivateConfig.cmake" ]]; then
    # Some SDKs package the qmlls executable but omit the protocol SDK.
    dependency="$build/_deps/qtlanguageserver"
    prefix="$build/_deps/sdk"
    revision=6260474531374b0a0d3fc3779901ebe837ed9e3d
    if [[ ! -d "$dependency/.git" ]]; then
        git clone --depth 1 --branch v6.12.1 https://github.com/qt/qtlanguageserver.git "$dependency"
    fi
    [[ $(git -C "$dependency" rev-parse HEAD) == "$revision" ]] || {
        echo 'Unexpected qtlanguageserver revision; refusing an unpinned dependency.' >&2
        exit 1
    }
    cmake -S "$dependency" -B "$build/_deps/protocol-build" -GNinja \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF
    cmake --build "$build/_deps/protocol-build" --parallel 4
    cmake --install "$build/_deps/protocol-build"
    extra=(-DQT_ADDITIONAL_PACKAGES_PREFIX_PATH="$prefix")
fi
cmake -S "$repo/brix" -B "$build" -GNinja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=$tests "${extra[@]}"
cmake --build "$build" --parallel 3
[[ $tests == OFF ]] || ctest --test-dir "$build" --output-on-failure
