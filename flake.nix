{
  description = "Jans NixOS configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # Obsidian only: Electron 43.8.3 breaks its renderer (webFrame error, black window).
    # Costs about 1 GiB: its glibc differs, so Electron's whole library tree exists twice.
    # Drop this input when nixpkgs ships a fixed Electron.
    nixpkgs-obsidian.url = "github:NixOS/nixpkgs/da6dc0e7b26060f2f71ce3ef7088fb56ee44fa36";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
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
      url = "github:noctalia-dev/noctalia/v5.6.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Deliberately not following our nixpkgs: the uv2nix wheels are hashed
    # against the pinned one and a different tree breaks the build.
    # Pinned to the v1.0.2 tag (750c82d8). Client and agent server run the same
    # version. `nix flake update` does not move this input. Bump the revision by hand.
    hermes-agent.url = "github:NousResearch/hermes-agent/750c82d8c6ea29fe0d431cd71d4baef86692eb64";
    # Repackages Anthropic's official .deb. Drop this input when nixpkgs ships
    # claude-desktop (NixOS/nixpkgs#587988).
    claude-desktop = {
      url = "github:aaddrick/claude-desktop-debian";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
      system = "x86_64-linux";
      username = "jan";
      userfullname = "Jan Baer";
      hostArgs = hostname: {
        inherit
          system
          inputs
          username
          userfullname
          hostname
          ;
      };
      mkSystem =
        hostname:
        nixpkgs.lib.nixosSystem {
          specialArgs = hostArgs hostname;
          modules = [
            ./hosts/${hostname}/configuration.nix
            agenix.nixosModules.default
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                backupFileExtension = "hm-bak";
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = hostArgs hostname;
                users.${username} = import ./hosts/${hostname}/home.nix;
                sharedModules = [
                  agenix.homeManagerModules.age
                ];
                verbose = false; # Enable verbose home-manager activation
              };
            }
          ];
        };
      pkgs = nixpkgs.legacyPackages.${system};
      benchPython = pkgs.python3.withPackages (ps: [ ps.jiwer ]);

      helpers = pkgs.lib.mapAttrsToList pkgs.writeShellScriptBin {
        nhs = "nh os switch .";
        nhb = "nh os build .";
        nixos-show-lastchanges = "nix store diff-closures /run/*-system";
        nixos-show-allchanges = "nix profile diff-closures --profile /nix/var/nix/profiles/system";
        nixos-collect-garbage = ''sudo nix-collect-garbage --delete-older-than "''${1:-3}d"'';
        nix-build-hermes-desktop = "nix build .#hermes-desktop --out-link ~/hermes-desktop";
        dictate-bench = ''export PATH="${pkgs.lib.makeBinPath [ pkgs.gojq ]}:$PATH"; exec ${benchPython}/bin/python3 "$(git rev-parse --show-toplevel)/modules/home/desktop/dictate/bench/dictate_bench.py" "$@"'';
      };
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs [
        "jabasoft-tx"
        "jabasoft-pc2"
        "jabasoft-nixos-vm-01"
      ] mkSystem;

      # The client only ever talks to the agent on agent.home.janbaer.de, so the
      # bundled one is 1.5 GB of closure and the two most expensive derivations
      # in the build for nothing. Stays out of the system generation on purpose:
      # build with `nix-build-hermes-desktop` from the dev shell.
      packages.${system}.hermes-desktop =
        inputs.hermes-agent.packages.${system}.desktop.override {
          hermesAgent = pkgs.writeShellScriptBin "hermes" ''
            echo "This client is built for remote use against agent.home.janbaer.de." >&2
            exit 1
          '';
        };

      devShells.${system}.default = pkgs.mkShell {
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
            luau
          ]
          ++ helpers;
      };
    };
}
