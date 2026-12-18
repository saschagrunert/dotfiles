function ns -d "Run a command in the dotfiles nix dev shell"
    if not set -q DOTFILES
        echo "DOTFILES not set" >&2
        return 1
    end
    if test (count $argv) -gt 0
        nix develop $DOTFILES --command $argv
    else
        nix develop $DOTFILES --command fish
    end
end

complete -c ns -x -a '(__fish_complete_subcommand)'
