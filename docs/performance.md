# Graphics and performance

Start with **Auto GPU**, **software Qt Quick** and **hardware OpenGL modeling**. Software Qt is a sign-in/UI workaround, not a request for CPU rendering of your design. Keep these defaults until the sign-in page, a shaded model and the diagnostics all work.

## Choosing hardware

- `fusion-omarchy gpu` shows the requested policy. Use `fusion-omarchy gpu auto`, `fusion-omarchy gpu nvidia` or `fusion-omarchy gpu mesa` to save it for future launches. Prefer auto unless you need a particular stack. Discrete graphics may increase battery use.
- `FUSION_GPU=mesa fusion-omarchy diag` selects AMD/Intel just for that invocation. Substitute `nvidia` to require NVIDIA. A one-command override does not persist to the menu. Stop after a failed probe and investigate it. Do not bypass it.
- Auto looks for a proprietary NVIDIA display-class device, the NVIDIA driver tools and the Container Toolkit first. If unavailable, it looks for an AMD or Intel PCI render node. With multiple Mesa candidates, `vulkan-tools` on the host must identify the devices. Discrete wins over integrated, with lowest PCI address breaking ties. Two Mesa devices with the same vendor and device IDs cannot be distinguished by this GLX check. On multiple NVIDIA GPUs, the driver determines the adapter. Verify the model inside Fusion.
- For Mesa, the container requires accelerated GLX and a single Vulkan device matching the selected PCI **model**. NVIDIA requires the NVIDIA GL vendor and renderer plus an enumerated discrete NVIDIA Vulkan device. Neither test proves Fusion itself is rendering with that card. A reported software rasterizer, ambiguous device, failed X Composite check or missing Vulkan device is a failure, not a fallback.
- `fusion-omarchy qt software` restores the default. For a single UI experiment use `FUSION_QT=opengl fusion-omarchy launch`. We did not measure a consistent advantage. `fusion-omarchy launch --dpi 144` overrides automatic scaling; `--desktop 1600x900` requests a Wine virtual desktop, not a different Omarchy workspace. Leave the compositor and desktop configuration alone.
- OpenGL is seeded **only** where the preference file is absent. For advanced troubleshooting, with Fusion closed, backed up and with the owner's approval, `fusion-omarchy renderer dx11` switches the modeling driver to DX11 via DXVK; `fusion-omarchy renderer opengl` returns to OpenGL. The command checks stopped state, requires an understood XML layout and reports backup filenames. Keep backups private. This is not a benchmarked upgrade. The diagnostic still checks hardware OpenGL and Vulkan before launch.

## Optional: faster named views

The simplest change is in Fusion's graphics preferences: turn off **Animate view transitions**. Turn it on again to undo. In one controlled test of the earlier runtime, the median switch to a named view fell from about **911 ms to 52 ms**. That measures a skipped animation, not faster continuous orbit or a general frame-rate gain. Lower shading effects reduced GPU activity in that scene, not necessarily elapsed time or energy consumption.

`FusionTune` is a manual alternative. It changes application-wide preferences, which can persist. Note your three current values first. It only accepts the Custom preset in one of these combinations:

| Choice | Transitions | Ambient occlusion | Ground shadow |
| --- | --- | --- | --- |
| Q – Quick | Off | On | On |
| L – Lean | Off | Off | Off |
| R – All on | On | On | On |

**R is not a backup.** Restore your own original combination, manually if necessary. Unlinking a script does not undo its settings. If the script reports that rollback was not confirmed, check all three values before continuing.

## Experimental: periodic orbit interruptions

On Fusion 2707.1.23, short redraw interruptions recurred roughly every 6.75 seconds. This was **not** a 6.75-second freeze. Temporarily stopping the System Modeler add-in coincided with eight observed helper launches falling to zero in separate stationary recordings of about 54 seconds each. The stopped motion trials ended early. A fix for orbit, a frame-rate improvement and complete same-session visual scripting recovery have **not** been demonstrated.

`FusionSmooth` is a manual, version-locked experiment for that exact build and System Modeler 1.2.0.29. It may refuse current releases; leave its checks intact. **Do not use it if you use visual scripting or have any graph work in progress.** Save and close every design and return to Home first. `STOP` requests a stop for this session only. Leave **Run on Startup** enabled. To undo, return to empty Home, run it again and enter `START`. Check the add-in and visual scripting yourself. An unconfirmed action is not permission to repeat it: wait, inspect Scripts and Add-Ins, and use its Run control if needed. Re-enable Run on Startup there if it changed. Never remove or replace Autodesk files.

## Using a script by choice

Neither script is linked, run or registered automatically. The package stores inert copies in `/usr/share/fusion-omarchy/extras/`. If you choose to use one, inspect its source, then copy its **whole folder** into `~/Fusion-Omarchy/` without overwriting anything. In Fusion, use **Scripts and Add-Ins → + → Script or add-in from device**, choose `Z:\exchange\FusionTune` or `Z:\exchange\FusionSmooth`, select the script and click **Run**. Cancel leaves settings unchanged. Do not lower trust settings or enable automatic startup. To remove it, restore the intended state first, unlink it, then remove only your own copy if no longer needed. These scripts were tested with API fixtures; the interactive linking workflow has not been qualified on every release.
