#!/usr/bin/bash
# The entry point itself never runs as root. No implicit installation.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin
cd -- "$(dirname -- "$0")"
if [[ ! -x /usr/bin/python3 ]]; then
    case " $* " in
        *' --json '*) printf '%s\n' '{"schema":1,"ok":false,"state":"unknown","next_action":"stop","blockers":["python"],"blocker_hints":{"python":"Review the missing Arch python package with the owner."},"missing_packages":["python"]}' ;;
        *) echo 'Install the Arch python package first.' >&2 ;;
    esac
    exit 1
fi
exec /usr/bin/python3 -IB tools/setup.py "$@"
