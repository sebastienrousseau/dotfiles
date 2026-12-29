function bg-upgrade --description 'Background upgrade of all package managers'
    echo "🚀 Starting background upgrades (Homebrew and the dotfiles)..."
    if command -v brew >/dev/null; silent-run "brew upgrade"; end
    silent-run "dot config update"
    echo "Check status with 'pueue status'"
end
