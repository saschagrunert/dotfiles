function mdc -d "Make a directory and cd into it"
    test (count $argv) -eq 1 || begin
        echo "Usage: mdc <directory>" >&2
        return 1
    end
    mkdir -p "$argv[1]" && cd "$argv[1]"
end
