function kns -d "Set the namespace of the current kubernetes context"
    test (count $argv) -eq 1 || begin
        echo "Usage: kns <namespace>" >&2
        return 1
    end
    kubectl config set-context --current --namespace=$argv[1]
end

complete -c kns -x -a '(kubectl get ns -o name --request-timeout=2s 2>/dev/null | string replace namespace/ "")'
