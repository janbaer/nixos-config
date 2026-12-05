{ ... }:
{
  imports =
    [
      ./hardware-configuration.nix
      ./../common
      ./../../modules/nixos
    ];

  modules = {
    desktop.enable = true;
    docker.enable = false;
    webdav-mounts = {
      mailbox-drive.enable = false;
      seafile.enable = false;
    };
    nas-mounts.enable = false;
    network-hosts.enable = true;
    openssh.enable = true;
    printing.enable = false;
    scanners.enable = false;
    secrets.enable = true;
    yubikey.enable = false;
  };

  services.qemuGuest.enable = true;
  services.spice-vdagentd.enable = true;

  # Grow the root partition and ext4 to fill the disk after a resize in Proxmox.
  # growPartition only works while root is the last partition on the disk.
  boot.growPartition = true;
  fileSystems."/".autoResize = true;

  system.stateVersion = "25.05";
}
