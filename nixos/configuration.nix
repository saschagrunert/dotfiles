{
  nixpkgs,
  username,
  ...
}:
let
  # Set explicitly: the automatic nixpkgs.flake defaults only record the store
  # path, which drops the rev (nixpkgs#lib.version turns into 19700101.dirty)
  # and sends <nixpkgs> lookups through the global flake registry.
  nixPath = [ "nixpkgs=${nixpkgs}" ];
in
{
  imports = [
    ./hosts/desktop
    ./desktop.nix
    ./network.nix
    ./security.nix
    ./users.nix
    ./locale.nix
    ./packages.nix
    ./programs.nix
    ./virtualisation.nix
    ./services.nix
    ./fonts.nix
  ];

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Keep the build inputs of nix-direnv shells across garbage collections
      keep-outputs = true;
      keep-derivations = true;
      trusted-users = [ username ];

      # Every command in the dotfiles repository runs against a dirty tree.
      warn-dirty = false;

      # NIX_PATH wins over this, which only covers environments without it
      nix-path = nixPath;

      # Caches for the CRI-O, Security Profiles Operator and conmon-rs builds
      extra-substituters = [
        "https://cri-o-static.cachix.org"
        "https://security-profiles-operator.cachix.org"
        "https://conmon-rs.cachix.org"
      ];
      extra-trusted-public-keys = [
        "cri-o-static.cachix.org-1:7nyBWawUzH+cJuJlk4A9EUGtcIUl9ofEFvQ7F3zMpgw="
        "security-profiles-operator.cachix.org-1:YkygmHjgVaGFx0212oBgwS6ebjqKzXL/fh7hGRP2xlI="
        "conmon-rs.cachix.org-1:xOGcHEHYHocnlIF1C5aZBM7AJJHFNSE8Tjl5q1PYcbc="
      ];
    };

    inherit nixPath;
    channel.enable = false;

    registry.nixpkgs.flake = nixpkgs;

    # Local builds yield to the desktop
    daemonCPUSchedPolicy = "idle";

    optimise.automatic = true;

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };

  nixpkgs.config.allowUnfree = true;

  system.stateVersion = "25.05"; # First installed on 25.05, do not change
}
