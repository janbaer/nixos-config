# Jan's NixOS Config

This repo contains the NixOS and Home Manager configuration for all my systems. [![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/janbaer/nixos-config)

## Documentation

- [`docs/project.md`](./docs/project.md) — hosts, tech stack, architecture, secrets tiers and constraints.
- [`docs/design.md`](./docs/design.md) and [`docs/requirements.md`](./docs/requirements.md) — decisions that are not obvious from the code.
- [`docs/runbooks/`](./docs/runbooks) — step-by-step procedures.
- [`CHANGELOG.md`](./CHANGELOG.md) — breaking changes of each release.

## Initial Setup

Before applying this config to a new machine, enable flake support in the system's `configuration.nix`:

```nix
nix.settings.experimental-features = [ "nix-command" "flakes" ];
```

## Tooling

I use [nh](https://github.com/viperML/nh) as a Nix helper for cleaner command output and post-build diffs. To use it before applying the config for the first time, run:

```bash
nix shell nixpkgs#nh
```

## Helper Commands

The dev shell (`direnv allow` or `nix develop`) provides these commands:

- `nhs` — `nh os switch .`, the day-to-day rebuild with a diff.
- `nhb` — `nh os build .`, build and diff without a switch.
- `nixos-show-lastchanges` — changes since the last rebuild.
- `nixos-show-allchanges` — all changes between generations.
- `nixos-collect-garbage [days]` — delete generations older than the given number of days (default 3).
- `nix-build-hermes-desktop` — build the Hermes desktop client to `~/hermes-desktop`.

Scripts with more logic live in `scripts/`:

- `nixos-rebuild-verbose.sh` — verbose rebuild of the current host with trace and log capture in `/tmp`.
- `nixos-list-generations.sh` — list all generations and their status.
- `nixos-generation-diff.sh <g1> <g2>` — compare two generations.
- `nixos-reboot-required.sh` — check whether a reboot is needed.
- `nixos-check-pkg-channels.sh <package>` — compare a package's version across the stable channel tip, the locked `flake.lock` pin, and unstable. Use it to tell when a package floated from unstable via an overlay has been backported to stable and the overlay can be dropped.

Plain Nix commands that need no wrapper:

- `sudo nixos-rebuild switch --rollback` — revert to the previous generation.
- `nix flake update` — update all flake inputs. Pinned inputs are noted in `flake.nix` and are bumped by hand.

## Encryption

This config uses [agenix](https://github.com/ryantm/agenix) to manage secrets.

### Adding a New Machine

1. Enable SSH on the new machine so it has a host key.
2. Read its public key: `ssh-keyscan -t ed25519 -p22022 $(hostname)`
3. Add the key to `./secrets/agenix-rules.nix`.
4. Re-encrypt all secrets: `agenix --rekey`

### Encrypting a Secret

Use agenix to encrypt a file (it must already be listed in `agenix-rules.nix`):

```bash
agenix -e secret.age
```

To pipe content directly:

```bash
cat ~/.ssh/id_ed25519.pub | agenix -e secret.age
```

To run agenix without installing it:

```bash
nix shell github:ryantm/agenix
```

### Home Manager Secrets

Some secrets use a dedicated `agenix-home-key` for Home Manager compatibility. To edit these, pass the key explicitly:

```bash
agenix -i /run/agenix/agenix-home-key -e zsh-secrets.age
```

See `agenix-rules.nix` to identify which secrets require this key.

**References:** [NixOS Wiki — Agenix](https://nixos.wiki/wiki/Agenix) · [Jonas Carpay's guide](https://jonascarpay.com/posts/2021-07-27-agenix.html)

## First-Run Steps

After applying the config to a new machine, complete these one-time tasks:

### Import GPG Keys

Run `gpgImportKeys` in your terminal.

### Log In to Atuin

Atuin syncs shell history across machines. Run `atuinLogin` once per machine.

## Known Issues

- If `nix flake update` fails with `failed to insert entry: invalid object specified - package.nix`, delete `~/.cache/nix/` and retry.

## Nautilus / GVFS

The NAS shares (SMB, NFS) are mounted via `x-systemd.automount`. To prevent Nautilus from freezing ("Application not responding") when a server is offline, all remote mounts use the `x-gvfs-hide` option — GVFS ignores them completely and will never poll or display them in the sidebar.

The mounts still work normally from the terminal (e.g. `ls /mnt/music` triggers the automount). To browse the NAS from within Nautilus, use the address bar: `smb://jabasoft-ug/`.

## Hints

- To find the SHA256 hash of a NixOS configuration file, use `nix-prefetch-url`.

## Migrations

Per-release breaking changes and how they were fixed live in [`CHANGELOG.md`](./CHANGELOG.md) — useful when rolling the same release out to the remaining hosts.

Apply a major release migration with `boot` and a reboot, never with `switch`. The commands and the reason are in the Constraints section of [`docs/project.md`](./docs/project.md).

## AI-Skills

Two third-party skills help Claude work with this config.

- `nix` — a general reference for NixOS, nix-darwin, Home Manager, and Nix usage. Install it with:

  ```bash
  npx skills add https://github.com/shakhzodkudratov/nixos-and-flakes-skill --skill nix-and-flakes-skill
  ```

- `nixos-best-practices` — a narrower skill on flake structure and the overlay/`useGlobalPkgs` interaction. Install it with:

  ```bash
  npx skills add https://github.com/lihaoze123/my-skills --skill nixos-best-practices
  ```

Prefer `nixos-best-practices` for changes to this config. It targets the exact `useGlobalPkgs = true` setup in `flake.nix`, and CLAUDE.md requires it before any change.

