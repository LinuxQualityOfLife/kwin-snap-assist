#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
output=${1:?Pass an output directory}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_DATA_HOME="$tmp/data"
export XDG_CONFIG_HOME="$tmp/config"
export QT_QPA_PLATFORM=offscreen
mkdir -p -- "$output"
output=$(realpath -- "$output")

for plugin in snapassist windows-like-minimize; do
    cp -R -- "$root/$plugin" "$tmp/$plugin"
    cp -- "$root/LICENSE" "$tmp/$plugin/"
    (
        cd -- "$tmp/$plugin"
        cmake -E tar cf "$tmp/$plugin.kwinscript" --format=zip metadata.json contents LICENSE
    )
    kpackagetool6 --type KWin/Script --install "$tmp/$plugin.kwinscript"
    test -s "$XDG_DATA_HOME/kwin/scripts/$plugin/metadata.json"
    cp -- "$tmp/$plugin.kwinscript" "$output/"
done

for component in kcm hold-shortcuts; do
    cmake -S "$root/$component" -B "$tmp/$component" -G Ninja -DCMAKE_BUILD_TYPE=Release
    cmake --build "$tmp/$component" --parallel 2
done
install -Dm755 "$tmp/kcm/kcm_snapassist.so" "$tmp/stage/qt-plugins/kwin/effects/configs/kcm_snapassist.so"
cmake --install "$tmp/hold-shortcuts" --prefix "$tmp/stage"
test -s "$tmp/stage/qt-plugins/kwin/effects/plugins/metaarrowhold.so"
tar -czf "$output/kwin-snap-assist-native-build.tar.gz" -C "$tmp/stage" .
