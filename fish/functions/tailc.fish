function tailc -d "Tail curl output with auto-refresh"
    test (count $argv) -ge 1 || begin
        echo "Usage: tailc <url>" >&2
        return 1
    end
    set -l lines (math (tput lines) - 2)
    # Passed through the environment, so watch's shell does not parse the URL
    set -lx __TAILC_URL $argv[1]
    watch -n1 -- 'curl -sf -- "$__TAILC_URL" | tail -n '$lines
end
