---
title: Rekeying agenix secrets
state: draft
created: 2026-12-09
updated: 2026-12-09
reviewed: 2026-12-09
---

> **Status:** Draft — 2026-12-09
>
> **Open:**
>
> - Step 2b (one passphrase prompt via a tmpfs copy of the key) was never run.
> - Only the recipient-narrowing case (#37) was run end to end; adding a new host key was not.
> - The commands under "Creating or editing a single secret" come from the README and were not run here.

# Rekeying agenix secrets

## When to use
A recipient list in `secrets/agenix-rules.nix` changed: a new host key, a removed host, or a secret narrowed to fewer keys. The `.age` files keep their old recipients until they are rekeyed.

## Prerequisites
Your personal key `~/.ssh/id_ed25519` (recipient `jan`) and its passphrase, on a host where `/run/agenix/agenix-home-key` exists.

## Steps
1. **Change the recipients** in `secrets/agenix-rules.nix`.
   For a new host: enable SSH there, then read its host key on that host and add it as a new key.
   ```bash
   ssh-keyscan -t ed25519 -p22022 $(hostname)
   ```
   Expected: `nix flake check` passes.

2. **Rekey all secrets** from inside `secrets/` (agenix looks for `agenix-rules.nix` in the current directory).
   ```bash
   cd secrets
   agenix --rekey -i ~/.ssh/id_ed25519 -i /run/agenix/agenix-home-key
   ```
   Expected: `rekeying <file>...` for every file; the passphrase is asked once per system secret and is not echoed.
   If not: see below.

   2b. **Optional, one passphrase prompt:** decrypt the key once into tmpfs and remove it afterwards.
   ```bash
   k=$(mktemp -p "$XDG_RUNTIME_DIR") && cp ~/.ssh/id_ed25519 "$k" && ssh-keygen -p -N '' -f "$k" >/dev/null \
     && (cd secrets && agenix --rekey -i "$k" -i /run/agenix/agenix-home-key); rm -f "$k"
   ```

3. **Check the recipients** with each host key, on the hosts themselves. Output goes to `/dev/null`, so no secret reaches the terminal.
   ```bash
   sudo nix shell nixpkgs#age -c age -d -i /etc/ssh/ssh_host_ed25519_key secrets/<file>.age > /dev/null && echo OK
   ```
   Expected: `OK` on every host in the recipient list, `no identity matched any of the recipients` on every other host.

> **Warning:** a rekey protects only the new ciphertext. Old versions stay in git history, readable with the removed keys. If a key was removed because it may be compromised, rotate the secret itself (example: #69).

## Creating or editing a single secret
Also from inside `secrets/`. The file must already be listed in `agenix-rules.nix`.
```bash
agenix -e <file>.age                                       # opens $EDITOR
cat ~/.ssh/id_ed25519.pub | agenix -e <file>.age           # content from stdin
agenix -i /run/agenix/agenix-home-key -e zsh-secrets.age   # secrets for the agenix-home key
```
Which secrets need `agenix-home-key` is in `agenix-rules.nix` (`home-keys`).

## If it does not work
- **Passphrase is echoed:** two processes read the terminal, usually `-i <(agenix -d agenix-home-key.age)`. Press Ctrl-C, use `-i /run/agenix/agenix-home-key`. If the passphrase was shown, run `tmux clear-history`.
- **`no identity matched` while rekeying:** none of the `-i` keys is a recipient of that file. Rekey on a host whose key is, or add `sudo` and `-i /etc/ssh/ssh_host_ed25519_key` there.
- **`needs a rules file`:** you are not in `secrets/`.
