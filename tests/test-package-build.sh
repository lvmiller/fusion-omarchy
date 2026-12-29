#!/usr/bin/bash
# Inspect a local package without installing or starting any application.
set -euo pipefail
cd "$(dirname -- "$0")/.."
package=$(realpath -e "$1")
[[ -f $package && ! -L $package ]]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
[[ $(pacman -Qp "$package") == 'fusion-omarchy 0.1.0-1' ]]
license=$(bsdtar -xOf "$package" .PKGINFO | awk '/^license = / {print $3}')
[[ $license == MIT ]] || { echo 'Expected an MIT-licensed launcher package' >&2; exit 1; }
expected=(usr/bin/fusion-omarchy usr/lib/fusion-omarchy/{fusion-settings.py,fusion-panels,fusion-dockerctl}
    usr/share/licenses/fusion-omarchy/LICENSE
    usr/share/applications/fusion-omarchy{,-login}.desktop
    usr/share/fusion-omarchy/build/{Containerfile,NMachineSpecificOptions.xml,xdg-open}
    usr/share/fusion-omarchy/build/bin/{container-main,container-diag,container-install,fusion-lib.sh}
    usr/share/fusion-omarchy/extras/Fusion{Tune/FusionTune,Smooth/FusionSmooth}.{py,manifest}
    usr/share/doc/fusion-omarchy/{AGENTS.md,README.md,NOTICE.md,docs/performance.md,docs/testing.md})
printf '%s\n' "${expected[@]}" | LC_ALL=C sort > "$work/expected"
bsdtar -tf "$package" | awk '!/\/$/ && !/^\.(PKGINFO|BUILDINFO|MTREE)$/ {print}' | LC_ALL=C sort > "$work/actual"
diff -u "$work/expected" "$work/actual"
bsdtar -xf "$package" -C "$work" --no-same-owner
for f in "${expected[@]}"; do [[ -s $work/$f && ! -L $work/$f ]]; done
for f in "$work"/usr/bin/fusion-omarchy "$work"/usr/lib/fusion-omarchy/{fusion-panels,fusion-dockerctl} \
         "$work"/usr/share/fusion-omarchy/build/{xdg-open,bin/*}; do
    [[ -x $f ]]
done
cmp host/fusion "$work/usr/bin/fusion-omarchy"
cmp host/fusion-settings.py "$work/usr/lib/fusion-omarchy/fusion-settings.py"
cmp host/fusion-dockerctl "$work/usr/lib/fusion-omarchy/fusion-dockerctl"
cmp LICENSE "$work/usr/share/licenses/fusion-omarchy/LICENSE"
for f in container/{Containerfile,NMachineSpecificOptions.xml,xdg-open,bin/*}; do cmp "$f" "$work/usr/share/fusion-omarchy/build/${f#container/}"; done
for f in extras/Fusion*/*.{py,manifest}; do cmp "$f" "$work/usr/share/fusion-omarchy/$f"; done
for f in AGENTS.md README.md NOTICE.md docs/{performance,testing}.md; do cmp "$f" "$work/usr/share/doc/fusion-omarchy/$f"; done
python3 -IB - "$work/usr/share/doc/fusion-omarchy" <<'PY'
from pathlib import Path
import re, sys
base = Path(sys.argv[1])
for page in base.rglob('*.md'):
    for link in re.findall(r'\]\(([^)]+)\)', page.read_text()):
        if not link.startswith('https://'):
            path = (page.parent/link.split('#')[0]).resolve()
            assert path.is_relative_to(base) and path.is_file(), (page, link)
PY
for f in "$work"/usr/share/applications/*.desktop; do desktop-file-validate "$f"; done
grep -Fxq 'Exec=/usr/bin/fusion-omarchy __desktop' "$work/usr/share/applications/fusion-omarchy.desktop"
grep -Fxq 'Exec=/usr/bin/fusion-omarchy login %u' "$work/usr/share/applications/fusion-omarchy-login.desktop"
# Exercise actual XDG desktop discovery, without touching any real MIME preferences.
mkdir -p "$work"/{home,config}
update-desktop-database "$work/usr/share/applications"
handler=$(env -i HOME="$work/home" PATH=/usr/bin XDG_CURRENT_DESKTOP=generic XDG_CONFIG_HOME="$work/config" XDG_DATA_DIRS="$work/usr/share" xdg-mime query default x-scheme-handler/adskidmgr)
[[ $handler == fusion-omarchy-login.desktop ]]
readelf -h "$work/usr/lib/fusion-omarchy/fusion-panels" | grep -Eq 'Machine:.*X86-64'
printf 'pacman package: %s files, payload + XDG registration verified\n' "${#expected[@]}"
