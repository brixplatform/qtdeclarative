#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
#
# build-static.sh [BUILD_DIR]
#
# Builds this checkout's qmlls against its own minimal static Qt, the way Qt's
# standalone qmlls releases are built, and prints the output directory: the
# executable, the licence texts it ships under, and SOURCES naming exactly what
# it was built from. The result links no Qt library, so the system's Qt
# changing (a distribution update) cannot stop it from starting; it reads the
# system's QML types through the import paths its client passes.
#
# Qt is static, release, without GUI, ICU, D-Bus or plugin libraries from the
# system, so the binary needs only the C and C++ runtimes (on macOS, also the
# frameworks every Mac has). Each stage is kept and redone only when its pin (or
# this checkout's commit) moves.
set -euo pipefail

readonly QT_VERSION=6.12.1
readonly QTBASE_URL=https://github.com/qt/qtbase.git
readonly QTBASE_COMMIT=5af1a37e31a869cd6eb8a73d82e2c71a450e6634
readonly LANGUAGESERVER_URL=https://github.com/qt/qtlanguageserver.git
readonly LANGUAGESERVER_COMMIT=6260474531374b0a0d3fc3779901ebe837ed9e3d
readonly JOBS="${BRIX_BUILD_JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}"

repo=$(cd "$(dirname "$0")/.." && pwd)
build=${1:-"$repo/build-static"}
mkdir -p "$build"
build=$(realpath "$build")
prefix="$build/qt"
out="$build/out"

say() { printf 'build-static: %s\n' "$*" >&2; }

# A shallow checkout of one tag, refused unless it is the pinned commit.
fetch_pinned() {
    local url=$1 commit=$2 destination=$3
    if [[ ! -d "$destination/.git" ]]; then
        git clone --quiet --depth 1 --branch "v$QT_VERSION" "$url" "$destination" >&2
    fi
    [[ $(git -C "$destination" rev-parse HEAD) == "$commit" ]] || {
        say "$destination is not at the pinned $commit; refusing an unpinned dependency."
        exit 1
    }
}

stamp_current() { [[ -f "$1" && $(<"$1") == "$2" ]]; }

build_qtbase() {
    local stamp="$prefix/.qtbase" key="$QTBASE_COMMIT static-2"
    stamp_current "$stamp" "$key" && return 0
    say "building a static Qt $QT_VERSION base (once per pin)"
    fetch_pinned "$QTBASE_URL" "$QTBASE_COMMIT" "$build/src/qtbase"
    rm -rf -- "$build/qtbase-build" "$prefix"
    mkdir -p "$build/qtbase-build"
    # Everything that would link a system library is off or Qt's bundled copy:
    # a library the distribution later moves to a new soname would break the
    # binary exactly as a Qt update used to.
    (cd "$build/qtbase-build" && "$build/src/qtbase/configure" -prefix "$prefix" \
        -static -release -no-pch -no-sbom -nomake examples -nomake tests \
        -no-gui -no-widgets -no-icu -no-dbus -no-glib -no-openssl -no-zstd \
        -no-libudev -no-journald -no-feature-sql -no-feature-gssapi \
        -no-feature-brotli -no-feature-libproxy -no-feature-backtrace \
        -no-feature-liburing -qt-pcre -qt-zlib -qt-doubleconversion -qt-libb2 -- -G Ninja) >&2
    cmake --build "$build/qtbase-build" --parallel "$JOBS" >&2
    cmake --install "$build/qtbase-build" >&2
    printf '%s\n' "$key" >"$stamp"
}

build_languageserver() {
    local stamp="$prefix/.qtlanguageserver" key="$LANGUAGESERVER_COMMIT $QTBASE_COMMIT"
    stamp_current "$stamp" "$key" && return 0
    say "building the LSP protocol module"
    fetch_pinned "$LANGUAGESERVER_URL" "$LANGUAGESERVER_COMMIT" "$build/src/qtlanguageserver"
    rm -rf -- "$build/qtlanguageserver-build"
    "$prefix/bin/qt-cmake" -S "$build/src/qtlanguageserver" -B "$build/qtlanguageserver-build" -G Ninja \
        -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF >&2
    cmake --build "$build/qtlanguageserver-build" --parallel "$JOBS" >&2
    cmake --install "$build/qtlanguageserver-build" >&2
    printf '%s\n' "$key" >"$stamp"
}

# Incremental: a commit to this checkout recompiles what it changed.
build_qmlls() {
    local declarative="$build/qtdeclarative-build"
    if [[ ! -f "$declarative/CMakeCache.txt" ]]; then
        "$prefix/bin/qt-cmake" -S "$repo" -B "$declarative" -G Ninja \
            -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF -DQT_QMLLS_STANDALONE_PLUGINS=ON >&2
    fi
    cmake --build "$declarative" --parallel "$JOBS" --target qmlls >&2
    mkdir -p "$out"
    install -m 0755 "$declarative/bin/qmlls" "$out/qmlls.new"
    mv -f "$out/qmlls.new" "$out/qmlls"
}

# The licences the binary is distributed under, and the exact sources: what
# shipping it requires, beside it so a package cannot carry one without the other.
write_notices() {
    local module licenses="$out/licenses"
    rm -rf -- "$licenses"
    for module in "qtbase:$build/src/qtbase" "qtlanguageserver:$build/src/qtlanguageserver" "qtdeclarative:$repo"; do
        mkdir -p "$licenses/${module%%:*}"
        cp -- "${module#*:}"/LICENSES/* "$licenses/${module%%:*}/"
    done
    {
        printf 'qmlls is free software under GPL-3.0-only WITH Qt-GPL-exception-1.0;\n'
        printf 'the Qt libraries linked into it are LGPL-3.0-only (or GPL-2.0/3.0).\n'
        printf 'The texts are in licenses/. It was built from exactly these sources:\n\n'
        printf 'qtdeclarative  %s  %s\n' "$(git -C "$repo" rev-parse HEAD)" "https://github.com/brixplatform/qtdeclarative"
        printf 'qtbase         %s  %s (v%s)\n' "$QTBASE_COMMIT" "$QTBASE_URL" "$QT_VERSION"
        printf 'qtlanguageserver %s  %s (v%s)\n' "$LANGUAGESERVER_COMMIT" "$LANGUAGESERVER_URL" "$QT_VERSION"
        printf '\nwith brix/build-static.sh from that qtdeclarative commit.\n'
        if [[ -n "$(git -C "$repo" status --porcelain --untracked-files=no)" ]]; then
            printf '\nThe qtdeclarative checkout had uncommitted changes: this build is not for distribution.\n'
        fi
        printf '\nThird-party code in qtbase that the build compiles in is listed by each\n'
        printf 'src/3rdparty/*/qt_attribution.json of that qtbase commit.\n'
    } >"$out/SOURCES"
}

# The server's own Qt has no QML modules or headers: QtQuick's types and the
# headers that go-to-definition opens are the installed Qt's. Qt reads qt.conf
# beside a static executable too. Only these paths are named (the libraries' for
# the headers inside macOS's frameworks): the plugin path stays the server's own,
# so it never loads a plugin built for a shared Qt.
write_qt_conf() {
    local qtpaths system_qml system_headers system_libraries
    qtpaths="$(command -v qtpaths6 || echo /usr/lib/qt6/bin/qtpaths6)"
    system_qml="$("$qtpaths" --query QT_INSTALL_QML 2>/dev/null)" || system_qml=""
    system_headers="$("$qtpaths" --query QT_INSTALL_HEADERS 2>/dev/null)" || system_headers=""
    [[ -n "$system_qml" ]] || { say "no installed Qt QML directory found (qtpaths6)"; exit 1; }
    printf '[Paths]\nQmlImports=%s\nHeaders=%s\n' "$system_qml" "$system_headers" >"$out/qt.conf"
    if [[ $(uname -s) == Darwin ]]; then
        system_libraries="$("$qtpaths" --query QT_INSTALL_LIBS 2>/dev/null)" || system_libraries=""
        [[ -z "$system_libraries" ]] || printf 'Libraries=%s\n' "$system_libraries" >>"$out/qt.conf"
    fi
}

build_qtbase
build_languageserver
build_qmlls
write_qt_conf
write_notices
printf '%s\n' "$out"
