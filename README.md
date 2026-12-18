# Dotfiles

## My dotfiles, crafted with ❤️

This repository is a [NixOS flake](https://wiki.nixos.org/wiki/Flakes) that manages
both the system configuration and user environment via
[home-manager](https://github.com/nix-community/home-manager).

## Key Components

- **Desktop**: [sway](https://github.com/swaywm/sway) (Wayland compositor),
  [waybar](https://github.com/Alexays/Waybar),
  [alacritty](https://github.com/alacritty/alacritty),
  [mako](https://github.com/emersion/mako),
  [fuzzel](https://codeberg.org/dnkl/fuzzel).
  Themed with [dracula](https://github.com/dracula/gtk) (GTK),
  [bibata](https://github.com/ful1e5/Bibata_Cursor) (cursor),
  [papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme) (icons).
- **Editor**: [neovim](https://github.com/neovim/neovim) with
  [lazy.nvim](https://github.com/folke/lazy.nvim),
  native LSP, [blink.cmp](https://github.com/Saghen/blink.cmp),
  [conform.nvim](https://github.com/stevearc/conform.nvim),
  [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter),
  [fzf-lua](https://github.com/ibhagwan/fzf-lua),
  [dracula.nvim](https://github.com/Mofiqul/dracula.nvim).
- **Shell and tools**: [fish](https://github.com/fish-shell/fish-shell),
  [tmux](https://github.com/tmux/tmux),
  [git](https://github.com/git/git) +
  [delta](https://github.com/dandavison/delta) +
  [lazygit](https://github.com/jesseduffield/lazygit),
  [yazi](https://github.com/sxyazi/yazi),
  [fzf](https://github.com/junegunn/fzf),
  [zoxide](https://github.com/ajeetdsouza/zoxide),
  [ripgrep](https://github.com/BurntSushi/ripgrep).

See [`home/packages.nix`](home/packages.nix) for the user session packages
(desktop apps, CLI tools, language servers, linters) and
[`nixos/packages.nix`](nixos/packages.nix) for what root and the system
services need (toolchains, container runtimes, networking and debugging tools).

## Structure

```text
flake.nix                      # Nix flake entry point
shells.nix                     # Dev shells (base + per-project)
home.nix                       # Home-manager user config
Makefile                       # Build, lint, test
.editorconfig                  # Indentation, shared by shfmt and prettier
.github/
├── dependabot.yml             # Weekly GitHub Actions updates
└── workflows/test.yml         # CI: one job per make test target, plus make build
alacritty/                     # Terminal emulator config
bat/                           # Syntax highlighting config
btop/                          # System monitor config
clang/                         # Clang-format config
claude/                        # Claude Code settings and instructions
codex/                         # Codex system config, instructions shared with claude/
fish/                          # Shell config and functions
fuzzel/                        # Application launcher config
git/                           # gitconfig, gitignore
home/
└── packages.nix               # User session packages
lazygit/                       # Git TUI config
mako/                          # Notification daemon config
nvim/                          # Neovim config (lazy.nvim plugins)
rustfmt/                       # Rust formatter config
sway/
├── chrome-apps                # Starts the Chrome apps once the browser runs
├── config                     # Sway compositor config
└── mouse                      # Sets up the mouse DPI, buttons and LEDs via ratbagd
tests/
├── fixtures/project/          # Minimal project for make devshell-test
└── test_status.py             # Status script tests, run by make status-test
tmux/
├── scripts/                   # Status line helpers (path, git status, IP), copy-both
└── tmux.conf                  # Terminal multiplexer config
wallpaper/                     # Desktop wallpapers
yazi/                          # File manager config and theme
waybar/
├── config.jsonc               # Waybar module config
├── style.css                  # Waybar styling
├── claude                     # Claude plan usage and running sessions
├── cpu                        # CPU usage, per-core and process monitor
├── disk                       # Filesystem usage and disk I/O monitor
├── dnd                        # Do-not-disturb toggle
├── failed-units               # Failed systemd units indicator
├── fans                       # Fan speed monitor
├── gpu                        # GPU load and VRAM monitor
├── hwmon.sh                   # Shared hwmon lookup for fans/gpu/power/temps
├── memory                     # RAM, swap and process memory monitor
├── network                    # Bandwidth, connection and VPN monitor
├── nix-updates                # Pending nixpkgs updates indicator
├── nix-updates.jq             # Update grouping and tooltip, tested by make updates-test
├── power                      # Power consumption monitor
├── shared                     # Runs a monitor script once across bars
├── temps                      # Hardware temperature monitor
├── testdata/                  # Fixtures for make updates-test
└── tooltip.sh                 # Shared tooltip drawing: meters, graphs, headers
nixos/
├── configuration.nix          # Main NixOS config
├── desktop.nix                # Sway, Wayland env, polkit agent
├── hosts/
│   └── desktop/               # Machine-specific config
│       ├── default.nix        # Host imports
│       ├── hardware.nix       # Filesystems, swap
│       └── boot.nix           # Bootloader, initrd, kernel modules
├── packages.nix               # System packages (root and services)
├── programs.nix               # fish, neovim, gnupg, direnv, ...
├── virtualisation.nix         # podman, cri-o, libvirtd
├── services.nix               # greetd, pipewire, openssh, ...
├── network.nix                # Hostname, NetworkManager
├── security.nix               # Kerberos, PKI, sudo
├── users.nix                  # User accounts, groups, shell
├── locale.nix                 # Locale, timezone
└── fonts.nix                  # Nerd Fonts, Roboto, ...
```

Packages are split in two: `nixos/packages.nix` holds what root and the system
services need (toolchains used through `sudo`, container and networking tools),
`home/packages.nix` holds the user session. Home Manager is integrated into the
NixOS configuration, so changes to either list update the system closure and
are applied with `make switch`.

To add a new host, create a directory under `nixos/hosts/` with its own
`hardware.nix` and `boot.nix`, then add a new `nixosConfigurations` entry in
`flake.nix`. The machine-specific parts of `sway/config` (outputs, workspace
mapping, Chrome app assigns, input devices) are marked with comments.

## Installation

```fish
> git clone https://github.com/saschagrunert/dotfiles ~/.dotfiles
> cd ~/.dotfiles
> sudo nixos-rebuild switch --flake ~/.dotfiles#nixos
```

Change the `[user]` and `[sendemail]` sections in `git/gitconfig` to your own
name, email, GPG signing key and mail server first.

`codex/config.toml` is installed as `/etc/codex/config.toml`, the system layer
below `~/.codex/config.toml`. Codex keeps project trust in the user file,
outside the repository, and also writes the model chosen with `/model` there,
which then overrides the system file. Unlike the symlinked configs, edits to
the system file take effect after `make switch`.

## Rebuilding

After editing any configuration file, rebuild with:

```fish
> make switch
```

To validate the configuration locally:

```fish
> make test        # all lint checks and tests, see `make help`
> make check       # verify symlinks and required commands on a switched system
> make smoke       # run the waybar status scripts and validate their JSON
> make lint        # nixfmt, statix, deadnix
```

`make test` runs the linters and format checks, `nix flake check`
(`check-nix`), and the tests: status script recovery with fixtures
(`status-test`), editor config and commands without plugins (`nvim-test`),
the pending updates logic (`updates-test`), the sway config loaded headlessly
(`sway-lint`), the workflows with actionlint and zizmor (`actions-lint`) and
the project dev shell evaluated against a fixture (`devshell-test`).
`matrix-check` fails when the CI matrix and the `make test` targets differ.
`make nvim-tools` checks locally that the editor's language servers,
formatters and linters are installed; it is not part of `make test`.

`make test` does not build anything. Use `make build` to check that the
configuration still builds, or `make switch` to apply it. CI runs every `make
test` target plus `make build`, so a package that stopped building on
nixpkgs-unstable fails in a pull request instead of at switch time.

## Updating

To update flake inputs (nixpkgs, home-manager) to their latest versions:

```fish
> nix flake update --flake ~/.dotfiles
> make switch
```

The `up` fish function does both, then collects garbage and updates Rust. On
`main` it first pulls, and after the switch commits the changed `flake.lock`
as "Update nixpkgs" and pushes it.

The waybar `custom/nix-updates` module shows how many packages an update would
upgrade. Its tooltip shows the last successful check time; a stale result or
failed check stays visible until a refresh succeeds. A failed refresh does not
expire a valid cached result; automatic checks resume when that result expires
(after six hours by default) or `flake.lock` changes. Click again to retry sooner.
Automatic checks first wait up to a minute for an active NetworkManager
connection, so the check at login does not fail before the network is up.
Checks have a ten-minute deadline, configurable with `NIX_UPDATES_TIMEOUT`
(seconds). Dependabot keeps the GitHub Actions up to date.

## Development Shells

The flake provides two dev shells via `shells.nix`:

- **default**: Base C development environment (clang, pkg-config, glibc) used by
  the `ns` fish function for ad-hoc commands.
- **project**: Dynamically inherits build dependencies from any project that has
  a `nix/overlay.nix` and `nix/derivation.nix`. Used via
  [direnv](https://direnv.net) with a per-project `.envrc`:

```bash
watch_file nix/derivation.nix nix/overlay.nix ~/.dotfiles/shells.nix
use flake ~/.dotfiles#project --impure
```

Entering a project directory that has both files and no `.envrc` writes one
(see `fish/config.fish`); `watch_file` rebuilds the shell when those files
change. It is not allowed automatically, since the shell
runs the project's code: review it, then run `direnv allow`. From then on
direnv activates the shell with the project's dependencies. The `--impure`
flag is required because the shell reads `$PWD` to locate the project's nix
files at evaluation time.

## Neovim

Plugins are managed by [lazy.nvim](https://github.com/folke/lazy.nvim) and
install automatically on first launch. LSP servers, formatters and linters are
installed as Nix packages via `home/packages.nix`, and resolved from `PATH` by
`nvim-lspconfig`, `conform.nvim` and `nvim-lint`.

## Contributing

You want to contribute to this project? Wow, thanks! So please just fork it and
submit a pull request.
