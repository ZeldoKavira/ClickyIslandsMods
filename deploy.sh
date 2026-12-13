#!/usr/bin/env bash
# Hot-deploy the mods to Clicky Islands on the Steam Deck over SSH.
#
# Copies game/ (override.cfg + mods/) into the Deck's game folder. The loader polls mods/ every
# 0.5 s, so a running game picks the changes up by itself - no restart. Mod folders that no longer
# exist here are removed on the Deck (the loader unloads them). Only override.cfg changes, or the
# very first install, need a game restart.
#
#   ./deploy.sh          copy and report
#   ./deploy.sh --log    ...then show the end of mods/mods.log
#   (PC install: install.ps1)
set -euo pipefail
cd "$(dirname "$0")"
source deck.env

# Find the game on the Deck: internal drive or SD card, by appmanifest.
GAME="$($DECK 'bash -s' <<EOF
for f in ~/.local/share/Steam/steamapps/appmanifest_$APPID.acf /run/media/*/steamapps/appmanifest_$APPID.acf /run/media/*/*/steamapps/appmanifest_$APPID.acf; do
    [ -f "\$f" ] || continue
    dir=\$(sed -n 's/.*"installdir"[^"]*"\(.*\)".*/\1/p' "\$f" | head -1)
    echo "\$(dirname "\$f")/common/\$dir"; exit 0
done
EOF
)"
[[ -n "$GAME" ]] || { echo "Clicky Islands ($APPID) isn't installed on the Deck."; exit 1; }

first=""
$DECK "test -f \"$GAME/override.cfg\"" || first=1
keep="$(ls game/mods | tr '\n' ' ')"
tar -C game -cf - . | $DECK "cd \"$GAME\" && for d in mods/*/; do [ -d \"\$d\" ] || continue; n=\$(basename \"\$d\"); case \" $keep \" in *\" \$n \"*) ;; *) rm -rf \"\$d\"; echo \"removed old mod \$n\";; esac; done; tar -xf - 2>/dev/null"

if [[ -n "$first" ]]; then
    echo "Installed to $GAME - first install, takes effect next game launch."
elif $DECK "pgrep -f \"[C]licky Islands.exe\" >/dev/null"; then
    echo "Deployed to $GAME - the running game reloads it in about a second."
else
    echo "Deployed to $GAME - loads when the game starts."
fi

if [[ "${1:-}" == "--log" ]]; then
    sleep 2
    $DECK "tail -15 \"$GAME/mods/mods.log\" 2>/dev/null || echo '(no mods.log yet)'"
fi
