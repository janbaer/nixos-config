# Common configuration for all hosts
{ pkgs, inputs, hostname, username, ... }: {

  boot.initrd.verbose = false; # Activate for verbose logging output (check with journalctl -b)
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking = {
    hostName = hostname;
    networkmanager.enable = true;
    firewall.enable = true;
  };

  # Run unpatched dynamic binaries on NixOS
  # https://github.com/nix-community/nix-ld
  # Helps to run Codeium: https://www.reddit.com/r/Codeium/comments/1cpnzra/for_anyone_on_nixos_if_codeium_doesnt_work/
  programs.nix-ld = {
    enable = true;
    libraries = [ ];
  };

  environment.systemPackages = with pkgs; [
    git
    neovim
    ghostty.terminfo
    inputs.agenix.packages."${pkgs.stdenv.hostPlatform.system}".default
  ];

  nixpkgs = {
    overlays = [
      # 26.05's mongodb-compass calls `wrapGAppsHook` from inside buildCommand,
      # where $output is not in scope — that variable only exists during
      # fixupPhase, which buildCommand replaces. The hook now guards against
      # double execution with an associative array keyed on $output, so the
      # empty subscript aborts the build with "bad array subscript". Upstream
      # fixed it the same way in nixos-unstable; drop this once 26.05 has the
      # backport (compare pkgs/by-name/mo/mongodb-compass/package.nix).
      (final: prev: {
        mongodb-compass = prev.mongodb-compass.overrideAttrs (old: {
          buildCommand =
            builtins.replaceStrings
              [ "wrapGAppsHook $out/bin/mongodb-compass" ]
              [ "gappsWrapperArgsHook\nwrapGApp \"$out/bin/mongodb-compass\"" ]
              old.buildCommand;
        });
      })
    ];
    config.allowUnfree = true;
  };

  nix = {
    settings = {
      experimental-features = "nix-command flakes";
      trusted-users = [
        "root"
        username
      ]; # Set users that are allowed to use the flake command
    };
    # Configure automatic cleanup and also garbage-collect of old generations
    gc = {
      automatic = true;
      dates = "daily";
      options = "--delete-older-than 7d";
    };
    optimise.automatic = true;
  };
}
