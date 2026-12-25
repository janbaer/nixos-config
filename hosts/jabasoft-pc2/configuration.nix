{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./../common
    ./../../modules/nixos
  ];

  modules = {
    backup-to-nas.enable = true;
    backup-to-local.enable = true;
    desktop = {
      enable = true;
      hardware.enable = true;
    };
    docker.enable = true;
    webdav-mounts = {
      mailbox-drive.enable = true;
      seafile.enable = true;
    };
    nas-mounts.enable = true;
    network-hosts.enable = true;
    yubikey.enable = true;
    openssh.enable = true;
    printing.enable = true;
    scanners.enable = true;
    secrets.enable = true;
    sshTotp.enable = true;
    tomb.enable = true;
    virtualization.enable = true;
    zram.enable = true;
  };

  # Temporary: Lumen prototype dev server, reached through Caddy
  networking.firewall.allowedTCPPorts = [ 3010 ];

  services.flatpak.enable = true;

  system.stateVersion = "25.05";
}
