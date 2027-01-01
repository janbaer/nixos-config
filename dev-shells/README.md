# Dev Shells

Reusable development environments. Enter any of them from any project directory:

```bash
nix develop path:$HOME/Projects/nixos-config/dev-shells/go
nix develop path:$HOME/Projects/nixos-config/dev-shells/devops
```

To use one with direnv, add this to a project's `.envrc`:

```bash
use flake path:$HOME/Projects/nixos-config/dev-shells/go
```

The `go` and `devops` shells start your own zsh instead of bash (`[ -n "$PS1" ] && exec zsh` in the `shellHook`). The guard keeps `nix develop -c <cmd>` and direnv unaffected.

## Updating

Each shell has its own `flake.lock`, so `nix flake update` in the repo root does not move it. To get a version newer than the installed one, update the shell first:

```bash
nix flake update --flake path:$HOME/Projects/nixos-config/dev-shells/go
```

The `go` shell also names the minor version (`go_1_27`). Change it in `flake.nix` when a new one is out.

## Single tools

A tool without a fixed version needs no shell here. Run it straight from nixpkgs, as the `trivy` alias on `jabasoft-pc2` does:

```bash
nix run nixpkgs/nixpkgs-unstable#trivy -- image <image>
```
