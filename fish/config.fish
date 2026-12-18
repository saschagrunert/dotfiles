set -gx TERMINAL alacritty
set -gx GIT_DISCOVERY_ACROSS_FILESYSTEM 1
# NixOS sets DOTFILES and BROWSER, this covers shells started before a rebuild
set -q DOTFILES; or set -gx DOTFILES ~/.dotfiles
set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
set -gx FZF_DEFAULT_OPTS "\
    --color=fg:#f8f8f2,bg:#282a36,hl:#bd93f9 \
    --color=fg+:#f8f8f2,bg+:#44475a,hl+:#bd93f9 \
    --color=info:#ffb86c,prompt:#50fa7b,pointer:#ff79c6 \
    --color=marker:#ff79c6,spinner:#ffb86c,header:#6272a4 \
    --border --layout=reverse"
set -gx FZF_CTRL_T_COMMAND "fd --type f --hidden --follow --exclude .git"
set -gx FZF_CTRL_T_OPTS "--preview 'bat --color=always --style=numbers --line-range=:200 {} 2>/dev/null || head -200 {}'"
set -gx FZF_ALT_C_COMMAND "fd --type d --hidden --follow --exclude .git"

# GOPATH is Go's default, but kubernetes.fish and sudo -E builds rely on it.
# Appended, so tools installed with go install do not shadow Nix packages.
if test -d ~/go
    set -gx GOPATH ~/go
    fish_add_path --path --append $GOPATH/bin
end

test -d ~/.cargo/bin && fish_add_path --path --move ~/.cargo/bin
test -d ~/.local/bin && fish_add_path --path --move ~/.local/bin

# Everything below only matters for interactive shells
status is-interactive || return

source (status dirname)/aliases.fish

function fish_prompt
    set -l last_status $status
    set -l normal (set_color normal)
    set -l red (set_color ff5555)
    set -l purple (set_color bd93f9)
    set -l blue (set_color 8be9fd)
    set -l yellow (set_color f1fa8c)

    set -l prompt "> "
    set -l prompt_color

    switch $fish_bind_mode
        case default
            set prompt_color $blue $prompt
        case visual
            set prompt_color $yellow $prompt
        case '*'
            test $last_status = 0 && set prompt_color $purple $prompt || set prompt_color $red $prompt
    end

    echo -n -s $prompt_color $normal
end

function fish_greeting
end
function fish_title
end
function fish_mode_prompt
end

# Sets global variables only, so it has to run in every shell (about 5ms)
fish_config theme choose dracula

set -g fish_key_bindings fish_vi_key_bindings
function fish_user_key_bindings
    bind -M insert \ca beginning-of-line
    bind -M insert \ce end-of-line
    bind -M insert \cp up-or-search
    bind -M insert \cn down-or-search
    if command -q fzf
        source (path resolve (command -v fzf) | path dirname)/../share/fzf/key-bindings.fish
        fzf_key_bindings
        bind -M insert \cg fzf-cd-widget
    end
end

set -g fish_cursor_default block
set -g fish_cursor_insert block

# Generated shell integrations, cached and keyed on the tool binary path and
# flags. Use builtins (path resolve, read), since each external process costs
# startup time. Caches are written to a temporary file first, so a failed or
# concurrent generation never leaves a partial file with a valid header.
set -l _fish_cache ~/.cache/fish
set -q XDG_CACHE_HOME && set _fish_cache $XDG_CACHE_HOME/fish

set -l _zoxide_cache $_fish_cache/zoxide.fish
if command -q zoxide
    set -l _zoxide_args init fish --cmd j
    set -l _zoxide_key (path resolve (command -v zoxide)) $_zoxide_args
    if not test -f $_zoxide_cache; or not read -l _header <$_zoxide_cache; or test "$_header" != "# $_zoxide_key"
        mkdir -p $_fish_cache
        begin
            echo "# $_zoxide_key"
            zoxide $_zoxide_args
        end >$_zoxide_cache.$fish_pid
        and mv $_zoxide_cache.$fish_pid $_zoxide_cache
        or rm -f $_zoxide_cache.$fish_pid
    end
    test -f $_zoxide_cache && source $_zoxide_cache
end

# Set up the #project dev shell for repos that ship nix/derivation.nix and
# nix/overlay.nix, since their own flakes don't export devShells. The .envrc is
# not allowed here: the shell runs the project's code, so review it first.
# Paths are expanded now, since direnv evaluates the .envrc with bash.
function __auto_envrc --on-variable PWD
    test -e .envrc && return
    test -f nix/derivation.nix -a -f nix/overlay.nix || return
    printf '%s\n' \
        "watch_file nix/derivation.nix nix/overlay.nix $DOTFILES/shells.nix" \
        "use flake $DOTFILES#project --impure" >.envrc
    echo "Wrote .envrc for the $DOTFILES#project dev shell, review it and run: direnv allow" >&2
end
__auto_envrc

source (status dirname)/functions/kubernetes.fish
