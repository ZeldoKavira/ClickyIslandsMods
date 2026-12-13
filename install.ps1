param(
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\Clicky Islands",
    [switch]$Uninstall
)
# Installs the mod loader (override.cfg + mods\) beside "Clicky Islands.exe" on this PC.
# Nothing in the game's .pck is touched; -Uninstall removes both again.
# Installed mod folders that no longer exist here are removed, so renames don't leave
# stale copies behind. Safe while the game runs: the loader hot-reloads the changes.
# (For the Steam Deck use ./deploy.sh.)
$ErrorActionPreference = "Stop"
if (-not (Test-Path "$GameDir\Clicky Islands.exe")) { throw "Game not found in $GameDir" }
if ($Uninstall) {
    Remove-Item "$GameDir\override.cfg" -ErrorAction SilentlyContinue
    Remove-Item "$GameDir\mods" -Recurse -Force -ErrorAction SilentlyContinue
    "Removed mods from $GameDir"
    return
}
$src = "$PSScriptRoot\game"
if (Test-Path "$GameDir\mods") {
    $keep = Get-ChildItem "$src\mods" -Directory | ForEach-Object Name
    Get-ChildItem "$GameDir\mods" -Directory | Where-Object { $_.Name -notin $keep } | ForEach-Object {
        Remove-Item $_.FullName -Recurse -Force
        "Removed old mod $($_.Name)"
    }
}
Copy-Item "$src\*" $GameDir -Recurse -Force
"Installed to $GameDir"
