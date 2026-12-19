---
title: Managing the YubiKey FIDO2 SSH key
state: draft
created: 2026-12-14
updated: 2026-12-19
reviewed: 2026-12-14
---

> **Status:** Draft — 2026-12-19
>
> **Open:**
>
> - Only the key generation (step 2) was run, on 2026-12-14 on jabasoft-pc2, and step 3 (agenix secret). All other steps were never run.
> - The wiring from #74 (agenix deploy to `~/.ssh`, sk key authorized on pc2 and tx) is built but was not switched or logged in with yet.
> - The staging-directory variants of steps 2 and 3, the recovery and the revocation were never run.
> - The exact output of `ykman fido info` was not checked.
> - Removing an old key: only step 1 (reading the credential ID) was run. The `ykman fido credentials` commands come from `--help` of ykman 5.9.2.

# Managing the YubiKey FIDO2 SSH key

## When to use
- A new or replaced YubiKey needs the FIDO2 SSH key that serves as the second SSH factor on jabasoft-pc2 and jabasoft-tx.
- A client lacks `~/.ssh/id_ed25519_sk`, and SSH to pc2 or tx asks for the TOTP code although the YubiKey is plugged in.

## What the files are
`~/.ssh/id_ed25519_sk` is the key handle file, not a private key. It contains the public key, the application ID (`ssh:jabasoft`), the touch and PIN flags and the credential ID that tells the YubiKey which key to use. The private key never leaves the YubiKey, so the file is useless without it. Because the key is resident, the YubiKey also stores the handle, and `ssh-keygen -K` recreates the file on any machine. Every client needs the file: agenix delivers it, `-K` is the fallback.

## Prerequisites
A FIDO2 PIN on the YubiKey (resident keys need it), and `/run/agenix/agenix-home-key` on the host for step 3.

## Steps

### New or replaced YubiKey

1. **Check the FIDO2 PIN**
   ```bash
   ykman fido info
   ```
   Expected: the PIN is reported as set.
   If not: `ykman fido access change-pin` sets one.

2. **Generate the resident key** in a private staging directory, with an empty passphrase (agenix protects the file). Do not write to `~/.ssh`: on a deployed host `id_ed25519_sk` is managed by agenix and `id_ed25519_sk.pub` is a link into the read-only Nix store.
   ```bash
   d=$(mktemp -d)
   ssh-keygen -t ed25519-sk -O resident -O verify-required -O application=ssh:jabasoft -O user=jan -C "jan@$(hostname)" -f "$d/id_ed25519_sk"
   ```
   `application` (must begin with `ssh:`) and `user` are the names the YubiKey shows for the credential. `verify-required` makes every login ask for the FIDO2 PIN; the server demands it too (`ssh-totp.nix`), so a key without it is refused. None of these can be changed later, only by generating a new key.
   Expected: the YubiKey asks for the PIN and a touch, then `$d/id_ed25519_sk` and `$d/id_ed25519_sk.pub` exist; `ssh-keygen -l -f "$d/id_ed25519_sk.pub"` ends in `(ED25519-SK)`, and `ykman fido credentials list` shows `ssh:jabasoft` with user `jan`.
   If a passphrase was set by mistake: `ssh-keygen -p -f "$d/id_ed25519_sk"`, new passphrase empty.

3. **Store the handle file in agenix**. On first setup add `"id_ed25519_sk.age".publicKeys = home-keys;` to `secrets/agenix-rules.nix`. Then from inside `secrets/`, in the same shell as step 2:
   ```bash
   mkdir -p "$d/old" && cp -p id_ed25519_sk.age id_ed25519_sk.pub "$d/old/" 2>/dev/null
   if agenix -i /run/agenix/agenix-home-key -e id_ed25519_sk.age < "$d/id_ed25519_sk" \
     && agenix -i /run/agenix/agenix-home-key -d id_ed25519_sk.age | cmp - "$d/id_ed25519_sk" \
     && cp "$d/id_ed25519_sk.pub" id_ed25519_sk.pub; then
     rm -r "$d"
   else
     rm -f id_ed25519_sk.age id_ed25519_sk.pub && cp -a "$d/old/." . && echo "restored, staging kept in $d"
   fi
   ```
   Expected: no output; `id_ed25519_sk.age` and `id_ed25519_sk.pub` in `secrets/` are new and the staging directory is gone. A failed decryption gives empty input to `cmp`, so it fails the chain as well.
   If not: `restored, staging kept in $d` means both files are back as they were before the block, or absent on first enrollment. Fix the cause (see "If it does not work" in `runbook-rekeying-agenix-secrets.md`) and run the block again.

4. **Deploy** on pc2 and tx, each on its own host, with the console in reach.
   ```bash
   nhs
   ```
   Expected: `ssh -p 22022 jabasoft-tx.home.janbaer.de` from pc2 (and back) asks for the PIN and a touch and logs in without a TOTP prompt.
   If not: the TOTP path still works; roll back with `sudo nixos-rebuild switch --rollback`.

### Recovering the handle file when the agenix secret is lost

agenix puts the handle file on every client, so this is only needed when `secrets/id_ed25519_sk.age` is gone or broken.

1. **Download the resident keys** into a private staging directory.
   ```bash
   d=$(mktemp -d) && (cd "$d" && ssh-keygen -K) && for f in "$d"/*.pub; do echo "$f"; ssh-keygen -l -f "$f"; done
   ```
   Expected: after the PIN, one key pair per resident key, each with its fingerprint.
   If not: `No keys to download` means the key on this YubiKey is not resident; generate a new one (steps 1 to 4).

2. **Pick the pair** whose fingerprint matches `ssh-keygen -l -f secrets/id_ed25519_sk.pub`, and store its private file with step 3 (`< "$d/<file>"`, without the `cp` of the `.pub`). Do not copy it into `~/.ssh`: the next switch would conflict with the agenix-managed file.
   Expected: after `nhs`, `ssh-keygen -y -f ~/.ssh/id_ed25519_sk | ssh-keygen -l -f -` shows the same fingerprint as `secrets/id_ed25519_sk.pub`, and a login to pc2 or tx asks for a touch.

### Revoking a lost YubiKey

1. **Remove the key from the servers** without touching the files the client side reads: in `modules/nixos/ssh-totp.nix` delete the `users.users.${username}.openssh.authorizedKeys.keys = [ ... ];` entry, then `nix flake check`.
   Expected: the check passes; `nix eval .#nixosConfigurations.jabasoft-pc2.config.users.users.jan.openssh.authorizedKeys.keys` lists no `sk-` key.

2. **Deploy** on pc2 and tx (`nhs`, console in reach).
   Expected: SSH to both hosts still works with the GPG key plus TOTP; the old handle file on the clients is useless without the lost YubiKey.

3. **Enroll the replacement**: steps 1 to 3 under "New or replaced YubiKey", then restore the entry from step 1, then step 4 on both hosts.
   Expected: the login test of step 4 passes with the new YubiKey.

### Removing an old SSH key from the YubiKey

Only resident keys are stored on the YubiKey. A non-resident key has nothing to delete there; remove its handle file and its line in `authorized_keys`. A key in the OpenPGP applet is no FIDO credential and is handled with `ykman openpgp`.

1. **Read the credential ID of the key to keep** from its handle file.
   ```bash
   python3 -I - ~/.ssh/id_ed25519_sk <<'EOF'
   import sys, base64, struct
   lines = open(sys.argv[1]).read().split('\n')
   b = base64.b64decode(''.join(l for l in lines if l and not l.startswith('-----')))
   def s(b, p):
       n = struct.unpack('>I', b[p:p+4])[0]; return b[p+4:p+4+n], p+4+n
   p = len(b"openssh-key-v1\0")
   for _ in range(3): _, p = s(b, p)
   p += 4; _, p = s(b, p); priv, _ = s(b, p)
   q = 8
   for _ in range(3): _, q = s(priv, q)
   q += 1; kh, _ = s(priv, q)
   print(kh.hex())
   EOF
   ```
   Expected: one hex string. On 2026-12-14 it began with `ff48f573`.
   If not: the file has a passphrase; remove it first (step 2 above).

2. **List the credentials**
   ```bash
   ykman fido credentials list --csv
   ```
   Expected: after the PIN, one line per credential; SSH keys have the RP ID `ssh:`. The one whose credential ID matches step 1 stays.

3. **Delete the old one** with a unique part of its credential ID. This cannot be undone.
   ```bash
   ykman fido credentials delete <part-of-old-credential-id>
   ```
   Expected: ykman asks for confirmation, then the credential is gone.

4. **Check**
   ```bash
   ykman fido credentials list
   ```
   Expected: only the credential from step 1 is left under `ssh:`. Remove the old public key from every `authorized_keys` it is still in.

## If it does not work
- **ssh asks for the PIN, then for TOTP without waiting for a touch:** the FIDO2 PIN was wrong, for example the one of another YubiKey. ssh asks only once and reports it as `signing failed for ED25519-SK ... incorrect passphrase supplied to decrypt private key`, directly above the TOTP prompt. Cancel and log in again with the right PIN.
  - After three wrong PINs in a row the YubiKey refuses the right one too, until it is unplugged and plugged in again.
  - `ykman fido access verify-pin` checks the PIN without a login, and a correct one resets the retry counter. After 8 wrong PINs FIDO2 is locked, and only a reset helps, which deletes all FIDO2 credentials on the YubiKey.
- **ssh asks for TOTP without asking for the PIN first:** the handle file is missing or has another name. `ssh -v` shows which identity files were tried.
- **YubiKey lost:** see "Revoking a lost YubiKey".

## Related
- `runbook-rekeying-agenix-secrets.md`
- Issue #74
