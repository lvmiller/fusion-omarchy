# Project and third-party notices

Fusion Omarchy is an independent community project. It is not produced, sponsored, warranted or supported by Autodesk or the Omarchy project. Autodesk and Autodesk Fusion are trademarks of Autodesk, Inc. Other names belong to their respective owners.

This project's integration scripts, configuration, documentation, tests and packaging are available under the [MIT License](https://github.com/lvmiller/fusion-omarchy/blob/main/LICENSE). The package installs a copy at `/usr/share/licenses/fusion-omarchy/LICENSE`. This license does not cover Autodesk Fusion, third-party downloads, product names or logos. Those rights and terms remain with their respective owners.

There is **no** Autodesk application, account, entitlement, commercial font, Windows component, GPU driver, Wine prefix or prebuilt runtime in the source or pacman package. Building the local image retrieves Arch Linux packages and the following components from their respective projects. Refer to their upstream terms and notices:

- [Arch Linux base image](https://hub.docker.com/_/archlinux) and [Arch packages](https://archlinux.org/packages/)
- [Wine](https://www.winehq.org/), [Kron4ek Wine builds](https://github.com/Kron4ek/Wine-Builds), [Wine Mono](https://gitlab.winehq.org/mono/wine-mono), [Wine Gecko](https://gitlab.winehq.org/wine/wine-gecko)
- [DXVK](https://github.com/doitsujin/dxvk) and [Winetricks](https://github.com/Winetricks/winetricks)

During interactive setup, the container retrieves the Fusion Admin installer from Autodesk and prepares Microsoft components for Wine. The [WebView2](https://developer.microsoft.com/en-us/microsoft-edge/webview2/) bootstrapper comes from Microsoft's delivery network. The legacy `atmlib` source is a Windows 2000 service pack from the mirror used by Winetricks (`x3270.bgp.nu`), not a Microsoft server. This project verifies all three downloads against fixed SHA-256 values before use. Only the required library is extracted from the service pack. Microsoft's bootstrapper then obtains the Evergreen runtime, which can change independently.

Winetricks also retrieves MSXML and DirectX components from Microsoft, and fonts from third-party mirrors including GitHub and SourceForge. Some steps extract files without a separate dialog. Use this setup only if you are authorized to use those components and the Autodesk installer under their applicable terms. Read the [Autodesk terms](https://www.autodesk.com/company/terms-of-use/en/general-terms) and [Microsoft terms](https://www.microsoft.com/licensing/terms) before proceeding. Do not redistribute the resulting image, prefix or downloads on the assumption that a local install grants that right.
