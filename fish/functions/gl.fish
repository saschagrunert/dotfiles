# fetch.prune drops gone remote branches, gpl then prunes the local ones
function gl -d "Pull and prune local branches gone on the remote"
    git pull && gpl
end
