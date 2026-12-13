# Recover the game's project (readable .gd) into decomp\ (git-ignored). Re-run after a game update.
$game = "C:\Program Files (x86)\Steam\steamapps\common\Clicky Islands\Clicky Islands.pck"
Remove-Item "$PSScriptRoot\decomp" -Recurse -Force -ErrorAction SilentlyContinue
& "C:\Users\bruta\ClaudeTools\gdre\gdre_tools.exe" --headless --recover="$game" --output="$PSScriptRoot\decomp"
