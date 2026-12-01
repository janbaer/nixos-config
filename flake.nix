{
  description = "Jans NixOS configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    # Obsidian only: Electron 43.8.3 breaks its renderer (webFrame error, black window).
    # Costs about 1 GiB: its glibc differs, so Electron's whole library tree exists twice.
    # Drop this input when nixpkgs ships a fixed Electron.
    nixpkgs-obsidian.url = "github:NixOS/nixpkgs/da6dc0e7b26060f2f71ce3ef7088fb56ee44fa36";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia = {
      # Only the home module is used; the package comes from nixpkgs. The tag must
      # match pkgs.noctalia so the module fits the installed version; an assertion
      # in modules/home/desktop/hyprland/noctalia.nix fails the evaluation otherwise.
      url = "github:noctalia-dev/noctalia/v5.0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Deliberately not following our nixpkgs: the uv2nix wheels are hashed
    # against the pinned one and a different tree breaks the build.
    # Pinned to a revision (2026-11-28) so that `nix flake update` does not move
    # the client to an untested upstream state. Bump the revision by hand.
    hermes-agent.url = "github:NousResearch/hermes-agent/d71a65744c569c1cd01a713692542a8d163e106b";
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      agenix,
      ...
    }@inputs:
    let
      mkSystem =
        pkgs: system: hostname: username: userfullname:
        pkgs.lib.nixosSystem {
          specialArgs = {
            inherit system;
            inherit inputs;
            inherit username;
            inherit userfullname;
            inherit hostname;
          };
          modules = [
            ./hosts/${hostname}/configuration.nix
            agenix.nixosModules.default
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                backupFileExtension = "hm-bak";
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = {
                  inherit username;
                  inherit userfullname;
                  inherit hostname;
                  inherit inputs;
                  inherit system;
                };
                users.${username} = import ./hosts/${hostname}/home.nix;
                sharedModules = [
                  agenix.homeManagerModules.age
                ];
                verbose = false; # Enable verbose home-manager activation
              };
            }
          ];
        };
      pkgs = nixpkgs.legacyPackages."x86_64-linux";
      benchPython = pkgs.python3.withPackages (ps: [ ps.jiwer ]);

      helpers = pkgs.lib.mapAttrsToList pkgs.writeShellScriptBin {
        nhs = "nh os switch .";
        nhb = "nh os build .";
        nixos-show-lastchanges = "nix store diff-closures /run/*-system";
        nixos-show-allchanges = "nix profile diff-closures --profile /nix/var/nix/profiles/system";
        nixos-collect-garbage = ''sudo nix-collect-garbage --delete-older-than "''${1:-3}d"'';
        nix-build-hermes-desktop = "nix build .#hermes-desktop --out-link ~/hermes-desktop";
        dictate-bench = ''exec ${benchPython}/bin/python3 "$(git rev-parse --show-toplevel)/modules/home/desktop/dictate/bench/dictate_bench.py" "$@"'';
      };
    in
    {
      nixosConfigurations = {
        jabasoft-tx = mkSystem nixpkgs "x86_64-linux" "jabasoft-tx" "jan" "Jan Baer";
        jabasoft-pc2 = mkSystem nixpkgs "x86_64-linux" "jabasoft-pc2" "jan" "Jan Baer";
        jabasoft-nixos-vm-01 = mkSystem nixpkgs "x86_64-linux" "jabasoft-nixos-vm-01" "jan" "Jan Baer";
      };

      # The client only ever talks to the agent on agent.home.janbaer.de, so the
      # bundled one is 1.5 GB of closure and the two most expensive derivations
      # in the build for nothing. Stays out of the system generation on purpose:
      # build with `nix-build-hermes-desktop` from the dev shell.
      packages."x86_64-linux".hermes-desktop =
        inputs.hermes-agent.packages."x86_64-linux".desktop.override {
          hermesAgent = pkgs.writeShellScriptBin "hermes" ''
            echo "This client is built for remote use against agent.home.janbaer.de." >&2
            exit 1
          '';
        };

      devShells."x86_64-linux".default = pkgs.mkShell {
        packages =
          with pkgs;
          [
            nh
            nvd
            nixfmt
            benchPython
            sox
            curl
            jq
            gopass
          ]
          ++ helpers;
      };
    };
}
