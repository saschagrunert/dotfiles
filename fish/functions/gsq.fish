function gsq -d "Squash the branch into one signed-off commit on its merge base"
    set -l current (git rev-parse --abbrev-ref HEAD)
    set -l default (gldb)
    if test "$current" = "$default"
        echo "Refusing to squash on default branch ($default)" >&2
        return 1
    end
    if not git diff --quiet; or not git diff --cached --quiet
        echo "Working tree is dirty; commit or stash changes first" >&2
        return 1
    end
    set -l base (gmb)
    test -n "$base" || begin
        echo "Failed to determine merge base" >&2
        return 1
    end
    set -l head (git rev-parse HEAD) || return
    # Start the editor with the messages of the squashed commits,
    # without their sign-offs, -s adds one
    set -l msg "$(git log --reverse --format=%B $base..HEAD | string match -rv '^Signed-off-by: ')"
    git reset --soft $base || return
    # scissors keeps message lines starting with # (like #123)
    if not git commit -s -e --cleanup=scissors -m "$msg"
        # Restore the branch, a failed commit (aborted editor, signing) would
        # leave it reset to the merge base
        git reset --soft $head
        echo "Commit failed, restored $current" >&2
        return 1
    end
end
