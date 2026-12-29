# Local build from a reviewed checkout. No network, privilege or install hooks.
pkgname=fusion-omarchy
pkgver=0.1.0
pkgrel=1
pkgdesc='Unofficial Autodesk Fusion launcher and Wine container integration for Omarchy'
arch=('x86_64')
url='https://github.com/lvmiller/fusion-omarchy'
license=('MIT')
depends=(bash coreutils diffutils gawk grep sed glibc util-linux systemd sudo polkit python
         libx11 libxext libnotify xdg-utils desktop-file-utils xorg-xauth xorg-xdpyinfo
         docker docker-buildx)
makedepends=(gcc pkgconf)
optdepends=('vulkan-tools: identify discrete cards on multi-GPU Mesa systems'
            'nvidia-container-toolkit: use the proprietary NVIDIA driver in Docker'
            'bubblewrap: Hyprland panel compatibility on alternate XWayland sockets'
            'jq: read fractional scaling from Hyprland')
options=('!debug')
source=('payload.sha256')
sha256sums=('1f2bb0a0cd8db3beef6f3294877ac6d5968fba30092d939e4cf7d9f26688e58b')

prepare() {
    # makepkg flattens local source paths. Preserve subdirectories using the
    # pinned allowlist, not a recursive copy of the checkout or caller's home.
    local digest file
    mkdir -p "$srcdir/tree"
    while read -r digest file; do
        [[ $digest =~ ^[a-f0-9]{64}$ && $file =~ ^[a-zA-Z0-9][a-zA-Z0-9._/-]*$ && $file != *..* ]] || return 1
        [[ -f $startdir/$file && $(realpath -e -- "$startdir/$file") == "$startdir/$file" ]] || return 1
        install -Dm644 "$startdir/$file" "$srcdir/tree/$file"
    done < "$srcdir/payload.sha256"
    cd "$srcdir/tree"
    sha256sum --check --strict "$srcdir/payload.sha256"
}

build() {
    cd "$srcdir/tree"
    cc $CPPFLAGS $CFLAGS -std=c11 -Wall -Wextra host/fusion-panels.c \
        -o "$srcdir/fusion-panels" $LDFLAGS $(pkg-config --cflags --libs x11 xext)
    sed 's|@BIN@|/usr/bin/fusion-omarchy|g' host/fusion-docker.desktop.in > "$srcdir/fusion-omarchy.desktop"
    sed 's|@BIN@|/usr/bin/fusion-omarchy|g' host/fusion-adskidmgr.desktop.in > "$srcdir/fusion-omarchy-login.desktop"
}

check() {
    cd "$srcdir/tree"
    local f
    for f in host/fusion host/fusion-dockerctl container/bin/* container/xdg-open; do
        bash -n "$f"
    done
    desktop-file-validate "$srcdir"/fusion-omarchy{,-login}.desktop
    sha256sum --check --strict --quiet "$srcdir/payload.sha256"
}

package() {
    cd "$srcdir/tree"
    local lib="$pkgdir/usr/lib/$pkgname" share="$pkgdir/usr/share/$pkgname" extra
    install -Dm755 host/fusion "$pkgdir/usr/bin/$pkgname"
    install -Dm755 -t "$lib" host/fusion-dockerctl "$srcdir/fusion-panels"
    install -Dm644 -t "$lib" host/fusion-settings.py
    install -Dm644 -t "$pkgdir/usr/share/applications" "$srcdir"/fusion-omarchy{,-login}.desktop
    install -Dm644 -t "$share/build" container/{Containerfile,NMachineSpecificOptions.xml}
    install -Dm755 -t "$share/build" container/xdg-open
    install -Dm755 -t "$share/build/bin" container/bin/{container-diag,container-install,container-main,fusion-lib.sh}
    for extra in FusionTune FusionSmooth; do
        install -Dm644 -t "$share/extras/$extra" "extras/$extra/$extra".{py,manifest}
    done
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
    install -Dm644 -t "$pkgdir/usr/share/doc/$pkgname" AGENTS.md README.md NOTICE.md
    install -Dm644 -t "$pkgdir/usr/share/doc/$pkgname/docs" docs/{performance,testing}.md
}
