{
  config,
  lib,
  pkgs,
  username,
  ...
}:
with lib;
let
  cfg = config.modules.sshTotp;
  yubikeyPub = fileContents ../../secrets/id_ed25519_sk.pub;
  yubikeyKey = "verify-required ${yubikeyPub}";
in
{
  options.modules.sshTotp.enable = mkEnableOption "TOTP second factor for SSH login (publickey + TOTP)";

  config = mkIf cfg.enable {
    age.secrets.google-authenticator = {
      file = ../../secrets/google-authenticator.age;
      path = "/home/${username}/.google_authenticator";
      owner = username;
      mode = "0600";
    };

    environment.systemPackages = [ pkgs.google-authenticator ];

    # security.pam.services.sshd.googleAuthenticator.enable is NOT used here: NixOS
    # only wires that convenience option in when unixAuth (or systemd-homed) is also
    # true, which it isn't on this key-only setup — the module would silently vanish
    # from the PAM stack. Defining the rule directly sidesteps that gate.
    security.pam.services.sshd = {
      u2f.enable = false; # otherwise a registered Yubikey alone satisfies SSH login, bypassing TOTP
      rules.auth.google_authenticator = {
        # Offset from `deny`'s order rather than a literal number, since built-in
        # order values can shift between nixpkgs releases (see that option's own docs).
        order = config.security.pam.services.sshd.rules.auth.deny.order - 100;
        control = "sufficient"; # must stop the stack on success, or the final `deny` rule always denies afterwards
        modulePath = "${pkgs.google-authenticator}/lib/security/pam_google_authenticator.so";
      };
    };

    users.users.${username}.openssh.authorizedKeys.keys = [ yubikeyKey ];

    assertions =
      let
        inherit (config.users.users.${username}.openssh) authorizedKeys;
      in
      [
        {
          assertion = hasPrefix "sk-ssh-ed25519@openssh.com " yubikeyPub;
          message = "modules.sshTotp: secrets/id_ed25519_sk.pub must be an sk-ssh-ed25519 key, because sshd ignores verify-required on any other key type and it would log in without TOTP.";
        }
        {
          assertion =
            length (remove yubikeyKey authorizedKeys.keys) == 1
            && !any (key: hasInfix "cert-authority" (toLower key)) authorizedKeys.keys
            && authorizedKeys.keyFiles == [ ];
          message = "modules.sshTotp: ${username} must have exactly one authorized key besides the YubiKey key, no cert-authority entry and no keyFiles, otherwise AuthenticationMethods `publickey,publickey` lets two other keys log in without TOTP or the YubiKey PIN.";
        }
      ];

    services.openssh = {
      authorizedKeysInHomedir = false;
      settings = {
        KbdInteractiveAuthentication = true;
        AuthenticationMethods = "publickey,keyboard-interactive publickey,publickey";
      };
    };
  };
}
