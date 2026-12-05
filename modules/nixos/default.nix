{ hostname, ... }:
let
  # Import the host-specific variables with defaults
  hostVariables = import (../../hosts/${hostname}/variables.nix);
  # Default to false if useTuxedo is not defined in variables.nix
  useTuxedo = hostVariables.useTuxedo or false;
in
{
  imports = [
    ./backup-to-nas.nix
    ./backup-to-local.nix
    ./desktop.nix
    ./docker.nix
    ./localization.nix
    ./network-hosts.nix
    ./nas-mounts.nix
    ./openssh.nix
    ./power-management.nix
    ./printing.nix
    ./scanners.nix
    ./secrets.nix
    ./ssh-totp.nix
    ./users.nix
    ./tomb.nix
    ./virtualization.nix
    ./webdav-mounts.nix
    ./wireguard.nix
    ./yubikey.nix
    ./zram.nix
  ]
  ++ (if useTuxedo then [ ./tuxedo-flake.nix ] else [ ]);
}
