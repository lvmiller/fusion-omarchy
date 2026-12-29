#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export WINEPREFIX=$tmp/data/prefix
export PATH="$tmp/bin:$PATH"
export WINE_LOG=$tmp/qt-env
launcher="$WINEPREFIX/drive_c/Program Files/Autodesk/webdeploy/production/build"
mkdir -p "$tmp/bin" "$tmp/data/run" "$WINEPREFIX/.fusion-docker" "$launcher/Autodesk Identity Manager"
for f in "$WINEPREFIX/.fusion-docker/installed" "$launcher"/FusionLauncher.exe{,.ini} \
    "$launcher/Fusion360.exe" "$launcher/Autodesk Identity Manager/AdskIdentityManager.exe"; do
    printf 'fixture' > "$f"
done
mkfifo "$tmp/data/run/login"
sed "s|/data/|$tmp/data/|g" container/bin/fusion-lib.sh > "$tmp/fusion-lib.sh"
sed -e "s|/data/|$tmp/data/|g" -e "s|/opt/fusion/bin/fusion-lib.sh|$tmp/fusion-lib.sh|" \
    container/bin/container-main > "$tmp/container-main"
cat > "$tmp/bin/wine" <<'SH'
#!/usr/bin/bash
printf '%s:%s:%s\n' "${QT_QUICK_BACKEND-unset}" "${WINEQT_QUICK_BACKEND-unset}" \
    "${QSG_RHI_BACKEND-unset}" > "$WINE_LOG"
exit 1
SH
chmod +x "$tmp/bin/wine"
unset FUSION_QT QT_QUICK_BACKEND WINEQT_QUICK_BACKEND QSG_RHI_BACKEND XAUTHORITY
failed=0
for mode in software opengl; do
    rc=0
    if [[ $mode == software ]]; then
        QSG_RHI_BACKEND=opengl bash "$tmp/container-main" || rc=$?
        expected=software:software:unset
    else
        FUSION_QT=opengl QT_QUICK_BACKEND=software WINEQT_QUICK_BACKEND=software \
            QSG_RHI_BACKEND=vulkan bash "$tmp/container-main" || rc=$?
        expected=unset:unset:opengl
    fi
    [[ $rc == 1 && $(<"$WINE_LOG") == "$expected" ]] || {
        printf 'Qt %s: expected %s, got %s\n' "$mode" "$expected" "$(<"$WINE_LOG")" >&2
        failed=1
    }
done
(( failed == 0 )) || exit 1
echo 'container Qt: ok'
