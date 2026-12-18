# Deletes on the fork remote only: "fork" if the repo has one, else "origin".
# Branches that the fork does not have are skipped, so upstream branches are
# never deleted.
function grm -d "Remove remote branches and their local copies"
    test (count $argv) -ge 1 || begin
        echo "Usage: grm <branch> [branch...]" >&2
        return 1
    end
    set -l remote origin
    contains fork (git remote) && set remote fork
    set -l failed 0
    set -l branches
    for branch in $argv
        if git show-ref -q --verify refs/remotes/$remote/$branch
            set -a branches $branch
        else
            echo "$remote has no branch $branch, skipping" >&2
            set failed 1
        end
    end
    test (count $branches) -ge 1 || return 1
    echo "Delete "(string join " " -- $remote/$branches)"? [y/N]"
    read -l confirm
    test "$confirm" = y || test "$confirm" = Y || return 1
    set -l current (git branch --show-current)
    for branch in $branches
        git push $remote :$branch; or begin
            set failed 1
            continue
        end
        # The deletion was confirmed, so the local copy goes too, even when
        # gpl would keep it
        if test "$branch" != "$current"; and git show-ref -q --verify refs/heads/$branch
            git branch -D $branch; or set failed 1
        end
    end
    gpl
    return $failed
end

complete -c grm -x -a "(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)"
