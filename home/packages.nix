{ pkgs, llvmVersion, ... }:
{
  # Packages that only the user session needs. Home Manager is integrated into
  # NixOS, so changes here also update and activate the system closure.
  # Anything root runs (toolchains used through sudo, container and networking
  # tools, kernel utilities) stays in nixos/packages.nix.
  home.packages = with pkgs; [
    # Desktop & UI
    alacritty
    fuzzel
    google-chrome
    grim
    libnotify
    mako
    networkmanagerapplet
    pavucontrol
    piper
    slurp
    wdisplays
    wl-clipboard

    # System utilities
    bat
    btop
    calc
    eza
    fd
    file
    fzf
    jq
    ripgrep
    tmux
    unrar
    unzip
    wget
    yazi
    zoxide

    # Development tools
    claude-code
    codex
    delta
    gh
    jira-cli-go
    # The system kubernetes package has no shell completions
    kubectl
    lazygit
    tree-sitter

    # LSP servers
    bash-language-server
    buf
    lua-language-server
    nil
    pyright
    taplo
    vscode-langservers-extracted
    vtsls
    yaml-language-server

    # Language tooling. The compilers themselves stay system-wide, since
    # sudo-driven builds (see fish/functions/kubernetes.fish) need them.
    pkgs."llvmPackages_${llvmVersion}".clang-tools
    gofumpt
    golangci-lint
    gopls
    gotools
    nodejs
    prettier
    python3Packages.osc
    ruff
    rustup

    # Virtualization front-ends. These run as the user, the daemons and the
    # container tooling stay in nixos/packages.nix.
    vagrant
    virt-manager

    # Cloud
    cosign
    google-cloud-sdk

    # Code quality & linting. conform.nvim and nvim-lint resolve nixfmt,
    # shfmt, statix, stylua and yamllint from PATH, bashls runs shellcheck.
    # The Makefile targets deliberately fetch their own copies through the
    # flake, so CI does not depend on this list.
    deadnix
    nixfmt
    shellcheck
    shfmt
    statix
    stylua
    typos
    yamllint

    # Media & documents, mostly yazi previewers
    exiftool
    imagemagick
    libarchive
    mediainfo
    wf-recorder

    # Nix tools
    cachix
  ];
}
