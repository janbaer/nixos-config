{ config, lib, pkgs, username, ... }:
with lib;
let
  cfg = config.modules.secrets;

  # Silences the post-quantum warning of age >= 1.4, see docs/design.md.
  ageQuiet = pkgs.writeShellScriptBin "age" ''
    AGE_PQC_WARNINGS=SILENCE_I_KNOW_ITS_NOT_SAFE exec ${getExe pkgs.age} "$@"
  '';
in
{
  options.modules.secrets.enable = mkEnableOption "System-level secrets management";

  config = mkIf cfg.enable {
    age.ageBin = getExe ageQuiet;
    home-manager.users.${username}.age.package = ageQuiet;

    # Decrypt the age key for home-manager to use
    # This key will be used for the en- and decryption
    # of all other secrets
    age.secrets.agenix-home-key = {
      file = ../../secrets/agenix-home-key.age;
      mode = "0400";
      owner = username; # The file has to be owned by the user, otherwise home-manage has no access to it
    };
  };
}
