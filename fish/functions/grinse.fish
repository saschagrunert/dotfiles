function grinse -d "Deep clean the git repo and its submodules"
    # git clean only works below the current directory, reset on the whole repo
    set -l top (git rev-parse --show-toplevel) || return
    echo "This will destroy all uncommitted changes. Continue? [y/N]"
    read -l confirm
    test "$confirm" = y || test "$confirm" = Y || return 1
    git -C $top clean -xfd
    and git -C $top submodule foreach --recursive git clean -xfd
    and git -C $top reset --hard
    and git -C $top submodule foreach --recursive git reset --hard
    and git -C $top submodule update --init --recursive
end
