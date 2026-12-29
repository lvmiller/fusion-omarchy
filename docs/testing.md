# Testing and compatibility reports

Use a fresh local checkout. Keep test directories outside any working installation. Never run a Windows installer, the installed launcher, a real privileged command or a live Docker daemon as a test. No test needs Autodesk credentials, a Wine prefix, a physical screen or GPU. Source review is still required before running code from a checkout.

## Build and inspect without installing

On current x86-64 Arch with the declared dependencies already installed:

```bash
bash ./install.sh --build
```

This stages only `payload.sha256` inputs plus the local packaging recipe, calls `makepkg` as the ordinary user and prints the resulting path and SHA-256. It does not use `makepkg -s`, `sudo`, Windows software or the Docker socket. It puts a new local pacman archive in a unique directory under `dist/`. A local package is not a completed vendor setup. Do not publish local archives or logs: Arch build metadata can identify the builder's environment.

Inspect your own trusted build, substituting the exact printed archive path:

```bash
pacman -Qip /path/to/fusion-omarchy-0.1.0-1-x86_64.pkg.tar.zst
bash tests/test-package-build.sh /path/to/fusion-omarchy-0.1.0-1-x86_64.pkg.tar.zst
```

The package test checks the file list, launcher, executable bits, compiled panel helper, copies of the container context, inactive scripts, both desktop entries and actual MIME resolution in a temporary data directory. Inspect only a package you built from reviewed sources. The local `PKGBUILD` needs the full source checkout, not just a standalone recipe or a `makepkg --source` archive.

## Offline regressions

Run `bash tests/run.sh` as an unprivileged user. In addition to the dependencies above this requires Bash, Python, Bubblewrap with unprivileged user namespaces, Xvfb (`xorg-server-xvfb`), Xauth, `xdpyinfo`, OpenSSL, `gio` (`glib2`), procps-ng and standard Arch tools. It fails if the required isolation or dependencies are unavailable. Do not weaken the sandbox or run the individual test files on a live desktop as a workaround.

The runner provides a synthetic home, private `/tmp`, isolated namespaces and read-only inputs. It excludes the system Docker socket, the session bus, GPU devices, user configuration and the real X11 and Wayland sockets. The X11 fixture further isolates the test server and probes and disables GLX; it tests access control rather than acceleration. Other tests cover GPU selection and rejection, argument forwarding, startup/exit behavior, a disposable partial prefix, preference recovery, download checks, login relay validation, host setup gates and the two optional script controllers. Docker, Windows, installer dialogs and GPU responses in fixtures are **test doubles**. For linting use `shellcheck -x install.sh host/fusion host/fusion-dockerctl container/bin/* container/xdg-open tests/*.sh` in the checkout.

## Updating the package

After an intentional payload edit review the affected file, recalculate its SHA-256 in `payload.sha256`, then pin the resulting manifest digest in `PKGBUILD`. The list of allowed inputs in `tools/setup.py`, the install map and package inventory must agree. Never package an entire working directory, account data, actual logs, captured displays, browser URLs, CAD models, prefixes, binary installers or container images. Version changes need a corresponding package release, setup version and image identifier. Test from a clean clone before sharing.

For a changed Autodesk installer, a maintainer should independently retrieve the official HTTPS download, check its origin, Authenticode signature, time stamp, signer and revocation information against trusted roots, and confirm that the new build still works under Wine before recommending it. Update the reviewed hash in `container/bin/container-install` and its checksum test together. Never automatically trust whichever bytes a host returns.

For WebView2, compare Microsoft's official Evergreen bootstrapper with its version-specific HTTPS delivery URL. Verify the primary Microsoft signature and time stamp separately from any secondary signatures. Update that URL, the digest and the synthetic test together. For `atmlib`, compare the mirrored service pack to the reviewed Winetricks digest. If changing Winetricks, recheck the verb cache paths and the exact prerequisite list. A damaged cache must fail before the corresponding installer or extraction runs. The Docker base and six image downloads have separate pins; Arch packages, the runtime downloaded by WebView2, other Winetricks-managed files and vendor self-updates can change. The complete runtime is not reproducible byte-for-byte.

## Hardware test matrix

A successful installation report separates each stage. The old runtime worked for local modeling on one Intel/NVIDIA hybrid machine with both automatic NVIDIA offload and an explicit Intel control. The package changes how the launcher, desktop entries, helper and image are delivered. A clean install of this package, graphical Polkit launch, sign-in, CAD acceptance, update and rollback on real machines require separate validation.

| Configuration | Check before the manual model test |
| --- | --- |
| Discrete NVIDIA, including a hybrid desktop | Toolkit injects the driver; NVIDIA GL and discrete Vulkan are reported. Check the actual model in Fusion. |
| Single AMD or Intel | The requested Mesa model matches accelerated GL and the exposed Vulkan device. |
| Integrated plus discrete Mesa | Confirm host `vulkaninfo --summary` and PCI IDs; ensure the discrete card wins. |
| Several identical Mesa adapters | Expected refusal if the requested renderer cannot be identified uniquely. |
| Missing display, unsupported GPU, remote daemon or other installation | Expected refusal, with the existing configuration preserved. |

For each new machine, note the reviewed Git commit, Omarchy version, GPU model(s), driver versions, selected graphics stack, preflight blocker codes, package version and success/failure of graphics diagnostics, launch, sign-in, modeling, re-open and clean exit. Include whether an issue occurs with the default settings and with optional scripts **absent**. Use the local test model in [the setup guide](../README.md). Record only a sanitized description; never submit host or account names, raw logs, tokens, callback URLs, desktop captures or design files.
