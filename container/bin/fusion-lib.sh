#!/usr/bin/bash
PROD="$WINEPREFIX/drive_c/Program Files/Autodesk/webdeploy/production"
export STAMPS="$WINEPREFIX/.fusion-docker"

vendor_file() {
    [[ -f $1 && -s $1 && ! -L $1 && $(realpath -e -- "$1") == "$1" ]]
}

has_modeler() {
    local file
    for file in "$PROD"/*/Fusion360.exe; do
        if vendor_file "$file"; then return 0; fi
    done
    return 1
}

find_launcher_dir() {
    local ini dir
    for ini in "$PROD"/*/FusionLauncher.exe.ini; do
        dir=${ini%/*}
        if vendor_file "$ini" && vendor_file "$dir/FusionLauncher.exe"; then
            printf '%s\n' "$dir"
            return 0
        fi
    done
    return 1
}

find_idmgr() {
    local file newest=''
    for file in "$PROD"/*/'Autodesk Identity Manager/AdskIdentityManager.exe'; do
        if vendor_file "$file" && [[ ! $newest || $file -nt $newest ]]; then newest=$file; fi
    done
    [[ $newest ]] || return 1
    printf '%s\n' "$newest"
}

log_to() {
    local log files
    umask 077
    mkdir -p /data/logs
    log="/data/logs/$1-$(date +%Y%m%d-%H%M%S).log"
    touch "$log"
    files=(/data/logs/"$1"-*.log)
    if (( ${#files[@]} > 10 )); then rm -f -- "${files[@]:0:${#files[@]}-10}"; fi
    if [[ $1 == install ]]; then
        exec > >(tee -a "$log") 2>&1
    else
        exec >>"$log" 2>&1
    fi
}

# Only scan this container's PID namespace. Wine renames its main thread,
# so match the executable (argv[0]), not comm or an arbitrary argument.
fusion_pid() {
    local path exe pid
    for path in /proc/[0-9]*/cmdline; do
        IFS= read -r -d '' exe 2>/dev/null <"$path" || continue
        case ${exe,,} in
            fusion360.exe|*/fusion360.exe|*\\fusion360.exe)
                pid=${path%/cmdline}
                echo "${pid##*/}"
                return 0 ;;
        esac
    done
    return 1
}

stop_on_exit() {
    local pid seen=0
    while :; do
        if pid=$(fusion_pid); then
            seen=1
            # pidwait returns 1 if the process exited before it attached.
            pidwait -p "$pid" || (( $? == 1 )) || return 1
            sleep 2  # allow a replacement Fusion process to take over
        elif (( seen )); then
            # Background Autodesk services otherwise keep wineserver alive.
            wineserver -k
            return
        else
            sleep 1
        fi
    done
}
