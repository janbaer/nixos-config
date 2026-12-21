{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs?ref=nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-darwin" "x86_64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      version = "0.77.0";
      hash = "sha256-ukyrvDvjTu9SZeP9dAX0EVPy/xwpcwg5mf5Os0Jzyi0=";
      vendorHash = "sha256-khUhBngLiZwt1/BAe/55hodjbkRzvdued6FHdB6+uF8=";
      # hash = nixpkgs.lib.fakeHash;
      # vendorHash = nixpkgs.lib.fakeHash;
    in
    {
      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          trivy = pkgs.trivy.overrideAttrs (old: {
            inherit version vendorHash;
            doCheck = false;
            src = old.src.override {
              tag = "v${version}";
              name = "trivy-${version}-source";
              inherit hash;
            };
          });
        in
        {
          default = pkgs.mkShellNoCC {
            buildInputs = [ trivy pkgs.go_1_27 ];
            shellHook = ''
              [ -n "$PS1" ] && echo "Trivy ${version} ready"
            '';
          };
        }
      );
    };
}
