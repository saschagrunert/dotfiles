# Branches with commits that did not reach the default branch are kept, for
# example unpushed work on a branch whose remote was deleted.
function gpl -d "Prune local branches that are gone on the remote"
    set -l current (git branch --show-current)
    set -l default (gdr)/(gldb)
    set -l failed 0
    for branch in (git for-each-ref --format='%(if:equals=gone)%(upstream:track,nobracket)%(then)%(refname:short)%(end)' refs/heads/ | string match -rv '^$')
        test "$branch" = "$current" && continue
        if not git merge-base --is-ancestor $branch $default 2>/dev/null
            set -l cherry (git cherry $default $branch 2>/dev/null)
            if test $status -ne 0; or string match -q -- '+*' $cherry
                echo "Keeping $branch, it has commits that are not on $default" >&2
                continue
            end
        end
        git branch -D $branch || set failed 1
    end
    return $failed
end
