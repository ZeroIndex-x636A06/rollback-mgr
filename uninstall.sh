#!/bin/bash

echo "=== Uninstalling Rollback Manager ==="

HOLD_FILE="$HOME/.config/rollback-mgr/holds.txt"

# Package names as rollback-mgr records them (same check as in rollback-mgr).
# The hold file is user-writable, so anything else is never acted on.
valid_pkg_name() { [[ $1 =~ ^[A-Za-z0-9@_+][A-Za-z0-9@._+:-]*$ ]]; }

# 1. Release every hold before tearing down. rollback-mgr itself removes each
# hold, checks with the package manager that it's gone and only then drops it
# from the hold file. That handles every hold type (pacman, apt, dnf,
# flatpak-user, flatpak-system and the older flatpak entries), edits only the
# IgnorePkg line of pacman.conf (issue #1), and gets the package name as an
# argument, never as shell text (issue #2).
if [ -s "$HOLD_FILE" ]; then
    echo "Releasing active package holds..."

    # Prefer the installed copy; fall back to the one next to this script
    MGR=/usr/local/bin/rollback-mgr
    if [ ! -x "$MGR" ]; then
        MGR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/rollback-mgr"
    fi
    if [ ! -f "$MGR" ]; then
        echo "Error: rollback-mgr wasn't found in /usr/local/bin or next to uninstall.sh, so the holds"
        echo "can't be released safely. Nothing was removed. Run uninstall.sh from the rollback-mgr folder."
        exit 1
    fi

    # Request sudo once upfront
    sudo -v

    mapfile -t entries < "$HOLD_FILE"
    still_held=()
    for entry in "${entries[@]}"; do
        IFS='|' read -r pkg type _ <<< "$entry"
        [ -n "$pkg" ] || continue
        if ! valid_pkg_name "$pkg"; then
            echo "   - Skipping a hold file entry that isn't a package name: $(printf '%q' "$pkg")"
            still_held+=("$(printf '%q' "$pkg") (not a package name)")
            continue
        fi
        case $type in
            pacman|apt|dnf|flatpak|flatpak-user|flatpak-system) ;;
            *)
                echo "   - Skipping $pkg: unknown hold type '$type'"
                still_held+=("$pkg ($type)")
                continue ;;
        esac
        echo "   - Unholding: $pkg ($type)"
        if ! bash "$MGR" __unhold "$type" "$pkg" < /dev/null; then
            still_held+=("$pkg ($type)")
        fi
    done

    if [ ${#still_held[@]} -eq 0 ]; then
        echo "All packages successfully unheld."
    else
        echo ""
        echo "These holds were NOT released:"
        printf '   - %s\n' "${still_held[@]}"
        echo "They are still listed in $HOLD_FILE."
        read -p "Continue uninstalling anyway? Those packages stay held. (y/N): " go_on
        if [[ ! "$go_on" =~ ^[Yy]$ ]]; then
            echo "Uninstall stopped. Nothing else was removed."
            exit 1
        fi
    fi
else
    echo "No active holds found. Proceeding with uninstallation..."
fi

echo "Stopping and disabling background timers..."
systemctl --user disable --now rollback-mgr.timer 2>/dev/null

echo "Removing systemd service files..."
rm -f ~/.config/systemd/user/rollback-mgr.service
rm -f ~/.config/systemd/user/rollback-mgr.timer
systemctl --user daemon-reload

echo "Removing executable from /usr/local/bin (requires sudo)..."
sudo rm -f /usr/local/bin/rollback-mgr

echo ""
if [ ${#still_held[@]} -gt 0 ]; then
    echo "Keep the config directory if you want a record of the holds that are still in place."
fi
read -p "Do you also want to completely delete your saved config data directory? (y/N): " del_config
if [[ "$del_config" =~ ^[Yy]$ ]]; then
    rm -rf ~/.config/rollback-mgr
    echo "🧹 Configuration data wiped."
fi

echo ""
echo "Uninstallation complete. Rollback Manager has been completely removed from your system."
