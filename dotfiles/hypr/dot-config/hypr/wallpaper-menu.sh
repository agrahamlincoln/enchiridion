#!/bin/bash
# Wallpaper controls for the Wayle bar module and its dropdown.
#
# Wraps `bijutsu wallpaper`, which drives wpaperd and rates the current
# wallpaper on the bijutsu server.
#
# Usage:
#   wallpaper-menu.sh status   # JSON for the bar module; nothing when no wallpaper is known
#   wallpaper-menu.sh list     # JSON lines for the picker dropdown
#   wallpaper-menu.sh select   # Run the picked action ($WAYLE_SELECTED)

set -euo pipefail

cmd=${1:-status}

# One picker row: value, label, icon, subtitle, active.
item() {
    jq -cn --arg value "$1" --arg label "$2" --arg icon "$3" \
        --arg subtitle "${4:-}" --argjson active "${5:-false}" \
        '{value: $value, label: $label, icon: $icon, active: $active}
         + (if $subtitle == "" then {} else {subtitle: $subtitle} end)'
}

case "$cmd" in
    status)
        status=$(bijutsu wallpaper status --json 2>/dev/null) || exit 0
        jq -c '{
            alt: (if .paused then "paused" else "running" end),
            tooltip: (.filename
                + (if .pack then "\n" + .pack else "" end)
                + (if .paused then "\nRotation paused" else "" end))
        }' <<<"$status"
        ;;

    list)
        if ! status=$(bijutsu wallpaper status --json 2>/dev/null); then
            echo '{"label": "No wallpaper from bijutsu", "value": ""}'
            exit 0
        fi
        filename=$(jq -r .filename <<<"$status")
        paused=$(jq -r '.paused == true' <<<"$status")
        # The rating lives on the server. When it cannot be read the rows say
        # so; picking one then reports the server's error in a notification.
        if rating=$(bijutsu wallpaper rate 2>/dev/null); then
            note=""
        else
            rating=""
            note="Rating unavailable"
        fi

        item like "Like" ld-heart-symbolic "$note" "$([[ $rating == like ]] && echo true || echo false)"
        item dislike "Dislike" ld-heart-crack-symbolic "$note" "$([[ $rating == dislike ]] && echo true || echo false)"
        item next "Next wallpaper" ld-skip-forward-symbolic
        item previous "Previous wallpaper" ld-skip-back-symbolic
        if [[ $paused == true ]]; then
            item toggle-pause "Resume rotation" ld-play-symbolic "Paused on this wallpaper"
        else
            item toggle-pause "Pause rotation" ld-pause-symbolic
        fi
        item open "Open in Bijutsu" ld-external-link-symbolic "$filename"
        ;;

    select)
        action="${WAYLE_SELECTED:-}"
        [[ -z "$action" ]] && exit 0
        case "$action" in
            like | dislike)
                # Picking the current rating again clears it. A failed read
                # falls through to the write, which reports the error.
                if [[ "$(bijutsu wallpaper rate 2>/dev/null || true)" == "$action" ]]; then
                    action=none
                fi
                args=(rate "$action")
                ;;
            next | previous | toggle-pause | open)
                args=("$action")
                ;;
            *)
                echo "Unknown action: $action" >&2
                exit 1
                ;;
        esac
        # Wayle discards the command's output, so a failure goes to a notification.
        if ! error=$(bijutsu wallpaper "${args[@]}" 2>&1 >/dev/null); then
            notify-send --app-name=Wallpaper "Wallpaper: ${args[*]} failed" "$error"
            exit 1
        fi
        ;;

    *)
        echo "Usage: wallpaper-menu.sh {status|list|select}" >&2
        exit 1
        ;;
esac
