function up -d "Update system"
    # The lock is recorded on main only, so a feature branch does not pick up
    # the update. Pull main first, so that commit lands on the current remote.
    set -l on_main false
    test "$(git -C $DOTFILES branch --show-current)" = main && set on_main true
    if $on_main
        git -C $DOTFILES pull --ff-only || return
    end
    nix flake update --flake $DOTFILES
    and sudo nixos-rebuild switch --flake $DOTFILES#nixos
    or return
    # Record the lock only once it built. Other staged changes stay out. A
    # failed commit or push only warns, so the cleanup below still runs.
    if $on_main; and not git -C $DOTFILES diff --quiet -- flake.lock
        git -C $DOTFILES commit -s -m "Update nixpkgs" -- flake.lock
        and git -C $DOTFILES push
        or echo "Recording flake.lock failed, commit or push it manually" >&2
    end
    sudo nix-collect-garbage -d
    and rustup update
    # The waybar indicator caches its result for hours, so refresh it here
    # instead of leaving the bar stale until its next interval.
    # Without a running waybar, for example over SSH, there is nothing to do.
    and begin
        pkill -RTMIN+9 waybar; or true
    end
end
