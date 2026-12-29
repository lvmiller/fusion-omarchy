# Fusion on Omarchy

Run Autodesk Fusion on an **x86-64 Omarchy desktop** using Docker, Wine and hardware OpenGL. This unofficial installer builds an Arch package for the launcher, then downloads Fusion from Autodesk on your computer. The installer is [MIT-licensed](https://github.com/lvmiller/fusion-omarchy/blob/main/LICENSE). Fusion itself is not included: you need your own Autodesk account and entitlement. Autodesk does not support this Linux configuration.

**First installation only.** If you already run Fusion on this machine, do not install over it. This is not an upgrade or migration tool. Keep the working launcher, prefix, local documents and browser handler intact.

## Give this to your AI assistant

> Help me install Autodesk Fusion from https://github.com/lvmiller/fusion-omarchy on this Omarchy desktop. Use a fresh checkout, record the commit, review AGENTS.md, README.md, NOTICE.md and the installer, and run `bash ./install.sh --check --json` as my desktop user. Show me the GPU choice, conflicts, missing packages and proposed changes first. Wait for my approval. Let me handle privilege prompts, terms and Autodesk sign-in. Stop on errors. Verify the package, graphics and a model separately.

The repository is public. Cloning it over HTTPS needs no GitHub login. Do not share passwords, access tokens, sign-in links or display cookies. The [assistant instructions](AGENTS.md) apply even when the AI has terminal access.

## Install yourself

Use a **local graphical terminal**, not a remote shell. Start in an empty working directory, as the user who will run Fusion:

```bash
git clone https://github.com/lvmiller/fusion-omarchy.git
cd fusion-omarchy
git rev-parse HEAD
```

Prefer a full commit ID agreed with the maintainer. To select a specific revision use `git checkout --detach <full-commit-id>` and verify `git rev-parse HEAD` again. Inspect `install.sh`, `tools/setup.py`, `PKGBUILD`, `payload.sha256`, `host/` and `container/` before executing them. Check [third-party terms](NOTICE.md). A checksum inside a repository does not establish its authorship. Never pipe a remote download into a shell or run the installer as root.

```bash
bash ./install.sh --check
```

This check makes no install, privilege request or Docker call. It reports blockers together. For JSON use `bash ./install.sh --check --json`. Exit **0** means the checked prerequisites passed, **1** means stop, **2** means invalid arguments. A missing display in an assistant's environment is not evidence of GPU failure. Check from the actual desktop instead of exporting another session's credentials.

`blocker_hints` explains each blocker without including raw diagnostic output. A verified, already-installed launcher does not need the host compiler just to resume or check the installation. The report's `next_action` is a recommendation, never permission:

| Value | Meaning |
| --- | --- |
| `stop` | Resolve the listed blockers with the owner. Do not install. |
| `review_install` | Review a new installation. |
| `review_resume` | Check an interrupted or package-only setup with its owner before resuming. |
| `verify_model` | The files are present. Do not reinstall; verify sign-in and modeling manually. |

### Requirements and changes to review

- Use a current, internally consistent x86-64 Arch/Omarchy installation with X11 or XWayland, a systemd user session, a normal local home directory and a working default browser. You need an Autodesk account and an appropriate Fusion entitlement, plus authorization to use the downloaded software. Allow several GB for downloads, the local image, Wine and Fusion, plus space for projects. The Fusion download alone was about 1.66 GB at packaging time.
- Install **only missing** prerequisites reported by the check. `git` and `python` are needed to get started; the package uses `base-devel`, `gcc`, `pkgconf`, `libx11`, `libxext`, `docker`, `docker-buildx`, `systemd`, `polkit`, `sudo`, `desktop-file-utils`, `libnotify`, `xdg-utils`, `xorg-xauth`, `xorg-xdpyinfo` and standard Arch system tools. For example, if only the build tools are absent, review `omarchy pkg add base-devel`. Review package transactions yourself. Do not refresh just the package database or force a partial upgrade.
- The **local system Docker Engine** must already be running. The installer does not start or reconfigure the daemon, change groups, install sudoers rules, edit your drivers or replace your desktop configuration. A remote, rootless or forwarded Docker service does not substitute for it. If Docker is missing or stopped, have the machine owner set it up separately before continuing.
- **NVIDIA:** a working proprietary driver, `nvidia-smi`, NVIDIA Container Toolkit and functioning Docker GPU access. **AMD/Intel:** a supported Mesa PCI render node. Multiple Mesa GPUs generally need `vulkan-tools` and the corresponding host Vulkan drivers. Auto prefers usable NVIDIA, then a discrete Mesa device over integrated when identifiable. Intel/AMD-only configurations are intended to work; no software rendering fallback is treated as a pass. See [graphics choices and limitations](docs/performance.md).
- Trust this as desktop software, **not a security sandbox**. The daemon is privileged. The application runs as your numeric UID/GID with capabilities dropped, but can use the network, GPU devices, shared host IPC and your X display. X clients can observe or affect other X clients. The embedded Qt web engine runs without its own Chromium sandbox for Wine compatibility. Use a trusted, single-user machine and trusted files. Do not turn off TLS verification, relax display security or add yourself to the Docker group for this installer.
- The package installs `/usr/bin/fusion-omarchy`, a root-owned helper and build context, two desktop entries, documentation and **inactive** example scripts. The browser integration advertises `adskidmgr:` system-wide. It does not set a new per-user preference. The helper requests standard terminal `sudo` or graphical Polkit authorization. It uses the local Docker socket only. Check for conflicts in other desktop accounts on shared machines.
- The Wine prefix, local caches, logs and runtime pipes live in `~/.local/share/fusion-omarchy/`. **`~/Fusion-Omarchy/` is writable from Fusion** as `Z:\exchange`. The container does not bind the entire host home. Keep private files out of the exchange. A temporary display authorization record may be needed while Fusion runs. Treat all logs, cache, prefix and session data as private.

Rerun the check after addressing blockers. Only on a **fresh**, eligible system, after reviewing these changes:

```bash
bash ./install.sh --install
```

Stay at the terminal. The installer asks for confirmation, builds locally as you, asks pacman to install the new package, verifies the result and the browser handler, prepares private directories, checks stopped state, builds the image, tests graphics and runs the Windows installers. You handle all prompts and terms. Cancel or stop if anything differs from what you reviewed. The setup never signs in for you.

**Wait for the terminal to say “Installation files verified” before launching from the menu.** If the Autodesk installer itself opens Fusion or a sign-in window before that message, close those installer-started windows normally without signing in. The installer waits for Wine to finish. The browser relay starts on a normal launch, not during setup. If a document is open, a dialog is unclear or the installer stays busy, stop and inspect locally rather than forcing an exit or starting a second copy.

## Verify it in stages

1. **Local installation:** `pacman -Q fusion-omarchy` should show `0.1.0-1`. `bash ./install.sh --verify --json` should report `ok: true`, `state: managed`, `handler: ours` and `vendor_ready: true`. This checks files, including the launcher, Fusion executable and Autodesk Identity Manager, not sign-in. The site may replace a download or Fusion may update itself independently of this package.
2. **Container graphics:** the helper checks graphics immediately before the Windows installer and each new launch. With Fusion closed, run `fusion-omarchy diag` to repeat just that test. Expect Wine, X Composite, a hardware OpenGL renderer and compatible Vulkan devices. Stop on errors. `fusion-omarchy status` reports image and container state. The image is `fusion-omarchy:0.1.0-1`; a running session is named `fusion-omarchy-<uid>`.
3. **Launch:** choose **Autodesk Fusion (Omarchy)** from the app menu or run `fusion-omarchy launch` in a local terminal. Approve only the expected request. Complete Autodesk sign-in in your browser, allow the `adskidmgr:` link back to Fusion, and wait for Home. A container ID or startup heartbeat does not mean sign-in succeeded.
4. **CAD:** make a disposable 40 × 30 mm rectangle, extrude 10 mm and edit the timeline to 12 mm. Select faces, orbit, pan and zoom. Export locally as F3D and STEP into the exchange, re-open and check the dimensions and editable F3D history. Check the GPU identified by Fusion's graphics diagnostics. If possible compare the Fusion process's GPU activity at rest and during orbit. A Vulkan listing alone does not show which GPU drew a model. Close normally, relaunch and check the local file again before trusting important work.

## Recovery and uninstall

- **No display, GPU or Docker:** use `bash ./install.sh --check` and `bash host/fusion doctor` locally. If your session specifies `XAUTHORITY`, it must contain a record for the active display. A stale terminal can point at an old session; open a new terminal from your desktop and check again. Do not copy cookies, change drivers, socket permissions, `xhost`, security policy or service settings just to pass a check. If the menu lacks an authentication agent, use `fusion-omarchy launch` from a terminal.
- **Interrupted install:** stop first. Check for open installer windows and a running session. After closing them normally, inspect the failure locally, fix its cause, then use the **same reviewed checkout**. If no package was installed and the state is `fresh`, start the install again. Only for an incomplete `managed` setup, after checking the previous result, run `bash ./install.sh --resume`. It reuses completed setup stages; it does not reinstall pacman files or replace a completed prefix. Never fabricate completion markers. If a marker disagrees with the files, stop and preserve the data.
- **Unrecognized data after an interruption:** if setup stopped between creating `~/.local/share/fusion-omarchy/` and writing `.setup-owner`, even an empty directory can block `--resume`. Stop and have the owner verify its origin and contents. Never invent the marker or delete the directory. If the owner confirms it is an empty, unused remnant of that setup, they can move it aside under a new name and rerun `--check` before deciding whether to resume.
- **Checksum failure:** Autodesk periodically replaces the installer at the same URL. The Microsoft WebView2 bootstrapper and the service pack used for `atmlib` are also pinned. Do not edit a hash, accept a Winetricks checksum exception, force a download or execute it by hand. Preserve any existing cache and look for a maintainer-reviewed update. The pinned bootstrapper still downloads a changing Microsoft runtime. See [download sources](NOTICE.md).
- **Browser does not open:** the relay starts `xdg-open` in a separate systemd user scope so quitting Fusion does not close a browser it started. A `browser handoff failed` entry in the private `logs/relay.log` can mean that scope creation or the opener failed. Check your local user session and default browser. The URL stays out of the unit description and relay log, but the desktop opener and browser receive it; keep process listings private.
- **Desktop entry conflict or browser does not return:** the desktop must search `/usr/share` (part of the default `XDG_DATA_DIRS`). Another `fusion-omarchy.desktop` or `fusion-omarchy-login.desktop` in a user or system applications directory can hide the packaged command. With Fusion open, inspect `xdg-mime query default x-scheme-handler/adskidmgr` locally. Expected: `fusion-omarchy-login.desktop`. A matching name alone is not proof that the right file wins. If another entry exists, stop and coordinate with its owner. Do not delete entries, paste the callback, retry authentication automatically or expose logs.
- **Exit:** save your work and quit Fusion normally. Wait for `fusion-omarchy status` to show stopped. `fusion-omarchy stop` is an emergency container stop, not a save command; it can lose unsaved work. Never use it as an automated fix.
- **Advanced recovery only:** `fusion-omarchy fix-counters` rewrites Fusion crash counters after checking stopped state, leaving `CEROption.xml.bak.*` backups. Do not run this during setup or to hide recurring crashes. `fusion-omarchy logs` is for private local inspection only.
- **Remove the package:** after confirming all sessions are closed and backing up unsynced work, the owner can review and run `sudo pacman -R fusion-omarchy`. This removes the packaged launcher, helper, build context and desktop entries. It intentionally keeps the Wine prefix, exchange, Docker image, local builds and dependencies. Confirm `pacman -Q fusion-omarchy` now reports not found. For a separate optional image cleanup, verify the image's `io.github.lvmiller.fusion-omarchy` label equals its tag and no other user needs it before removing just that tag. Never prune Docker or delete a prefix as part of an upgrade or rollback.

## What has actually been tested?

The underlying Docker/Wine configuration ran editable Fusion 2707.1.23 on an Intel HD 630 + GeForce GTX 1050 Ti notebook. GPU activity was measured during orbit on the NVIDIA and Intel paths, with local reopen and export checks. That is **not** a fresh installation of this package, nor proof for every Omarchy machine. This initial package should be treated as a test release. [Testing and compatibility reporting](docs/testing.md) explains the offline fixtures, real build checks and remaining hardware tests. [Optional performance experiments](docs/performance.md) stay off by default. In particular, the periodic viewport hitch is not a confirmed fix.
