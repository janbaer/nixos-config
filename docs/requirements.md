# Requirements

This document lists what the project must do, one requirement per line with a stable ID (R1, R2, ...) that `docs/design.md` refers to.

- **R1** The notebooks SHALL mount Seafile files through Seafile's own WebDAV endpoint, without a separate WebDAV service. *Check:* `ls /home/jan/mnt/seafile`
- **R2** Hosts with SSH TOTP SHALL accept, after the SSH key, either a TOTP code or the PIN plus a touch on a registered FIDO2 key as the second factor. *Check:* `ssh -p 22022 jabasoft-pc2` with and without the YubiKey.
