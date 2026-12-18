{
  config,
  osConfig,
  pkgs,
  dotfilesPath,
  ...
}:
let
  link = config.lib.file.mkOutOfStoreSymlink;
  dotfile = path: link "${dotfilesPath}/${path}";
  idleTimeout = 600;
  # Shared by the session daemons below. They are simple user services that
  # never need new privileges, namespaces or writable-executable memory.
  hardening = {
    NoNewPrivileges = true;
    RestrictNamespaces = true;
    MemoryDenyWriteExecute = true;
  };
in
{
  imports = [ ./home/packages.nix ];

  home = {
    stateVersion = "25.05";

    file = {
      ".hushlogin".text = "";
      ".clang-format".source = dotfile "clang/clang-format";
      ".gitconfig".source = dotfile "git/gitconfig";
      ".gitignore_global".source = dotfile "git/gitignore_global";
      ".rustfmt.toml".source = dotfile "rustfmt/rustfmt.toml";
      ".tmux.conf".source = dotfile "tmux/tmux.conf";
      ".tmux/scripts".source = dotfile "tmux/scripts";
      ".claude/settings.json".source = dotfile "claude/settings.json";
      ".claude/CLAUDE.md".source = dotfile "claude/CLAUDE.md";
      # Codex shares the global instructions with Claude Code
      ".codex/AGENTS.md".source = dotfile "claude/CLAUDE.md";
      # Separate config dir for claude-enmaas, so the gateway key does not clash
      # with the claude.ai login in ~/.claude. Sessions, memory, history, skills
      # and plugins are shared with ~/.claude, the login state is not.
      ".claude-enmaas/settings.json".source = dotfile "claude/settings.json";
      ".claude-enmaas/CLAUDE.md".source = dotfile "claude/CLAUDE.md";
      ".claude-enmaas/projects".source = link "${config.home.homeDirectory}/.claude/projects";
      ".claude-enmaas/history.jsonl".source = link "${config.home.homeDirectory}/.claude/history.jsonl";
      ".claude-enmaas/skills".source = link "${config.home.homeDirectory}/.claude/skills";
      ".claude-enmaas/plugins".source = link "${config.home.homeDirectory}/.claude/plugins";
    };

    # For GTK only. sway sets the cursor itself (sway/config), and the
    # XCURSOR_* session variables of this module are never loaded.
    pointerCursor = {
      enable = true;
      name = "Bibata-Original-Classic";
      package = pkgs.bibata-cursors;
      size = 24;
      gtk.enable = true;
    };
  };

  systemd.user.services = {

    # mako comes from home/packages.nix and is otherwise only D-Bus activated.
    # The unit starts it with the session, restarts it on failure and applies
    # the hardening above.
    mako = {
      Unit = {
        Description = "Mako notification daemon";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = hardening // {
        ExecStart = "${pkgs.mako}/bin/mako";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # The module below writes the unit, this only adds the hardening
    swayidle.Service = hardening // {
      RestartSec = 2;
    };
  };

  services.swayidle = {
    enable = true;
    timeouts = [
      {
        timeout = idleTimeout;
        command = ''${osConfig.programs.sway.package}/bin/swaymsg "output * power off"'';
        resumeCommand = ''${osConfig.programs.sway.package}/bin/swaymsg "output * power on"'';
      }
    ];
  };

  # Use the system man-db and its index caches instead of a second one
  programs.man.package = null;

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      # gsettings-desktop-schemas defaults this to false, the GTK settings
      # portal passes it on and Chrome 144+ then disables middle-click paste
      # of the primary selection.
      gtk-enable-primary-paste = true;
    };
  };

  gtk = {
    enable = true;
    colorScheme = "dark";
    theme = {
      name = "Dracula";
      package = pkgs.dracula-theme;
    };
    gtk4 = {
      theme = null;
      # libadwaita warns about gtk-application-prefer-dark-theme in settings.ini;
      # GTK 4 apps follow the dconf color-scheme set for GTK 3 instead
      colorScheme = null;
    };
    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };
    font = {
      name = "Roboto";
      size = 10;
    };
  };

  xdg = {
    mimeApps = {
      enable = true;
      defaultApplications = {
        "text/html" = "google-chrome.desktop";
        "x-scheme-handler/http" = "google-chrome.desktop";
        "x-scheme-handler/https" = "google-chrome.desktop";
        "x-scheme-handler/mailto" = "google-chrome.desktop";
        "image/png" = "google-chrome.desktop";
        "image/jpeg" = "google-chrome.desktop";
        "application/pdf" = "google-chrome.desktop";
      };
    };
    userDirs = {
      enable = true;
      createDirectories = true;
      setSessionVariables = false;
      desktop = "$HOME";
      documents = "$HOME/documents";
      download = "$HOME/downloads";
      music = "$HOME";
      pictures = "$HOME/pictures";
      publicShare = "$HOME";
      templates = "$HOME";
      videos = "$HOME";
      projects = "$HOME";
    };

    configFile = {
      "alacritty".source = dotfile "alacritty";
      "bat".source = dotfile "bat";
      "mako".source = dotfile "mako";
      "fuzzel".source = dotfile "fuzzel";
      "sway".source = dotfile "sway";
      "waybar".source = dotfile "waybar";
      "nvim".source = dotfile "nvim";
      "btop".source = dotfile "btop";
      "lazygit".source = dotfile "lazygit";
      "yazi".source = dotfile "yazi";

      # Linked file by file rather than as a directory, because fish writes
      # fish_variables next to its config and that would land in the repository.
      "fish/config.fish".source = dotfile "fish/config.fish";
      "fish/aliases.fish".source = dotfile "fish/aliases.fish";
      "fish/functions".source = dotfile "fish/functions";
    };
  };
}
