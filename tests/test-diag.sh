#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/home"
sed "s|/tmp/fusion-runtime\.|$tmp/fusion-runtime.|g" container/bin/container-diag > "$tmp/runtime-diag"
diag=$tmp/runtime-diag
# Other distributions can put this library in a multiarch directory.
# Substitute only the container's library path when it is absent on the host.
if [[ ! -r /usr/lib/libXcomposite.so.1 ]]; then
    touch "$tmp/home/libXcomposite.so.1"
    # Expand $HOME when the generated diagnostic runs with the fixture environment.
    # shellcheck disable=SC2016
    sed 's|/usr/lib/libXcomposite\.so\.1|"$HOME/libXcomposite.so.1"|' "$diag" > "$tmp/diag"
    diag=$tmp/diag
fi
cat > "$tmp/bin/wine" <<'SH'
#!/bin/sh
echo wine-11.19
SH
cat > "$tmp/bin/xdpyinfo" <<'SH'
#!/bin/sh
echo '    Composite  (opcode: 142)'
SH
cat > "$tmp/bin/glxinfo" <<'SH'
#!/bin/sh
if [ -n "${GL_FILE:-}" ]; then cat "$GL_FILE"; exit "${GL_RC:-0}"; fi
echo "OpenGL renderer string: ${RENDERER:-AMD Radeon Graphics}"
echo 'OpenGL core profile version string: 4.6'
exit "${GL_RC:-0}"
SH
cat > "$tmp/bin/vulkaninfo" <<'SH'
#!/usr/bin/bash
[[ $# == 1 && $1 == --summary ]] || exit 2
if [[ -n ${RUNTIME_RECORD:-} ]]; then
    [[ ${XDG_RUNTIME_DIR:-} == "${RUNTIME_RECORD%/*}"/fusion-runtime.* &&
       -d $XDG_RUNTIME_DIR && ! -L $XDG_RUNTIME_DIR &&
       $(stat -c '%u:%a' "$XDG_RUNTIME_DIR") == "$UID:700" ]] || exit 9
    printf '%s\n' "$XDG_RUNTIME_DIR" > "$RUNTIME_RECORD"
fi
if [[ -n ${VK_FILE:-} ]]; then cat "$VK_FILE"; exit "${VK_RC:-0}"; fi
echo 'Devices:'
i=0
for type in $TYPES; do
    printf 'GPU%s:\n' "$i"
    if [[ $type != missing ]]; then printf '\tdeviceType         = PHYSICAL_DEVICE_TYPE_%s\n' "$type"; fi
    # A type token in a name must never qualify a device.
    printf '\tdeviceName         = Test PHYSICAL_DEVICE_TYPE_DISCRETE_GPU\n'
    printf '\tdriverName         = Test driver\n'
    i=$((i + 1))
done
exit "${VK_RC:-0}"
SH
chmod +x "$tmp/bin/"*
ln -s /usr/bin/true "$tmp/bin/nvidia-smi"
run_diag() {
    env -i HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" "$@" bash "$diag" > "$tmp/output" 2>&1
}
fail() {
    cat "$tmp/output" >&2
    echo "test-diag: $*" >&2
    exit 1
}
expect_failure() {
    local reason=$1
    shift
    if run_diag "$@"; then fail "unexpected success for $*"; fi
    grep -Ei "^diag:.*$reason" "$tmp/output" >/dev/null || fail "missing $reason diagnostic for $*"
}

expect_failure Vulkan TYPES=CPU
for types in INTEGRATED_GPU DISCRETE_GPU 'CPU DISCRETE_GPU' 'INTEGRATED_GPU CPU'; do
    run_diag TYPES="$types" || fail "unexpected failure for $types"
    grep -Fq 'deviceName         = Test PHYSICAL_DEVICE_TYPE_DISCRETE_GPU' "$tmp/output" || fail 'missing device name'
    grep -Fq 'driverName         = Test driver' "$tmp/output" || fail 'missing driver name'
done
for type in OTHER VIRTUAL_GPU DISCRETE_GPU_EXTRA missing; do
    expect_failure Vulkan TYPES="$type"
done
expect_failure software TYPES=DISCRETE_GPU RENDERER='llvmpipe (LLVM 19.1.7, 256 bits)'
expect_failure glxinfo TYPES=DISCRETE_GPU GL_RC=3
expect_failure vulkaninfo TYPES=DISCRETE_GPU VK_RC=4

gl_fixture() {
    cat > "$tmp/$1.gl" <<EOF
Extended renderer info (GLX_MESA_query_renderer):
    Vendor: $2 ($4)
    Device: $3 ($5)
    Accelerated: yes
OpenGL vendor string: $2
OpenGL renderer string: $3
EOF
}
vk_device() {
    printf 'GPU%s:\n\tvendorID = %s\n\tdeviceID = %s\n\tdeviceType = PHYSICAL_DEVICE_TYPE_%s\n' "$@"
    echo '    deviceName = NVIDIA GeForce GTX'
    echo '    driverName = fixture'
}
gl_fixture amd AMD 'AMD Radeon RX 6700 XT' 0x1002 0x73df
gl_fixture intel Intel 'Mesa Intel HD Graphics 630' 0x8086 0x5912
printf 'OpenGL vendor string: NVIDIA Corporation\nOpenGL renderer string: NVIDIA GeForce GTX 1050/PCIe/SSE2\n' > "$tmp/nv.gl"
vk_device 0 0x1002 0x73df DISCRETE_GPU > "$tmp/amd.vk"
vk_device 0 0x8086 0x5912 INTEGRATED_GPU > "$tmp/intel.vk"
{ cat "$tmp/intel.vk"; vk_device 1 0x10de 0x1c81 DISCRETE_GPU; } > "$tmp/mixed.vk"
nv=('NVIDIA_DRIVER_CAPABILITIES=graphics,display,utility' __VK_LAYER_NV_optimus=NVIDIA_only)
mesa=(DRI_PRIME=pci-0000_03_00_0 FUSION_MESA_PCI_ID=1002:73df MESA_VK_DEVICE_SELECT_FORCE_DEFAULT_DEVICE=1)
run_diag "${nv[@]}" GL_FILE="$tmp/nv.gl" VK_FILE="$tmp/mixed.vk" || fail 'matching NVIDIA stack failed'
run_diag "${mesa[@]}" GL_FILE="$tmp/amd.gl" VK_FILE="$tmp/amd.vk" || fail 'matching AMD stack failed'
run_diag DRI_PRIME=pci-0000_00_02_0 FUSION_MESA_PCI_ID=8086:5912 GL_FILE="$tmp/intel.gl" VK_FILE="$tmp/intel.vk" || fail 'matching Intel stack failed'

# Run both review regressions even if the first assertion fails.
bad=0
(expect_failure OpenGL "${nv[@]}" GL_FILE="$tmp/intel.gl" VK_FILE="$tmp/mixed.vk") || bad=1
(expect_failure Vulkan "${mesa[@]}" GL_FILE="$tmp/amd.gl" VK_FILE="$tmp/intel.vk") || bad=1
(( bad == 0 )) || exit 1
expect_failure Vulkan "${nv[@]}" GL_FILE="$tmp/nv.gl" VK_FILE="$tmp/intel.vk"
sed 's/NVIDIA GeForce GTX 1050/Intel HD Graphics 630/' "$tmp/nv.gl" > "$tmp/wrong-renderer.gl"
expect_failure OpenGL "${nv[@]}" GL_FILE="$tmp/wrong-renderer.gl" VK_FILE="$tmp/mixed.vk"
{ vk_device 0 0x10de 0x1c81 CPU; vk_device 1 0x8086 0x5912 DISCRETE_GPU; } > "$tmp/split-nv.vk"
expect_failure Vulkan "${nv[@]}" GL_FILE="$tmp/nv.gl" VK_FILE="$tmp/split-nv.vk"
expect_failure OpenGL "${mesa[@]}" GL_FILE="$tmp/intel.gl" VK_FILE="$tmp/amd.vk"
expect_failure OpenGL "${mesa[@]}" GL_FILE="$tmp/nv.gl" VK_FILE="$tmp/amd.vk"
expect_failure 'PCI identity' DRI_PRIME=pci-0000_03_00_0 GL_FILE="$tmp/amd.gl" VK_FILE="$tmp/amd.vk"
sed 's/0x73df/0x0001/' "$tmp/amd.gl" > "$tmp/different-amd.gl"
expect_failure OpenGL "${mesa[@]}" GL_FILE="$tmp/different-amd.gl" VK_FILE="$tmp/amd.vk"
sed 's/Accelerated: yes/Accelerated: no/' "$tmp/amd.gl" > "$tmp/unaccelerated.gl"
expect_failure OpenGL "${mesa[@]}" GL_FILE="$tmp/unaccelerated.gl" VK_FILE="$tmp/amd.vk"
{ vk_device 0 0x1002 0x0001 DISCRETE_GPU; vk_device 1 0x8086 0x73df INTEGRATED_GPU; } > "$tmp/split.vk"
expect_failure Vulkan "${mesa[@]}" GL_FILE="$tmp/amd.gl" VK_FILE="$tmp/split.vk"
{ cat "$tmp/amd.vk"; vk_device 1 0x8086 0x5912 INTEGRATED_GPU; } > "$tmp/unfiltered.vk"
expect_failure Vulkan "${mesa[@]}" GL_FILE="$tmp/amd.gl" VK_FILE="$tmp/unfiltered.vk"
run_diag TYPES=DISCRETE_GPU RUNTIME_RECORD="$tmp/runtime" XDG_RUNTIME_DIR="$tmp/host-runtime" ||
    fail 'missing private container runtime directory'
[[ ! -e $(<"$tmp/runtime") && ! -e $tmp/host-runtime ]]
echo 'container diagnostics: ok'
