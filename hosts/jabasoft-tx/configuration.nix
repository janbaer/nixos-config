{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./../common
    ./../../modules/nixos
  ];

  modules = {
    backup-to-nas.enable = true;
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
    openssh.enable = true;
    power-management.enable = true;
    printing.enable = true;
    scanners.enable = true;
    secrets.enable = true;
    sshTotp.enable = true;
    tomb.enable = true;
    wireguard.enable = true;
    yubikey.enable = true;
  };

  # Panel self-refresh on the eDP display. The default mask is 2, the PSR bit
  # (0x8) is not set, so the display engine keeps scanning out a static image.
  # Drop back to 2 if the panel starts flickering.
  boot.kernelParams = [ "amdgpu.dcfeaturemask=0xa" ];

  # Battery/charge state for the Noctalia bar widget (Quickshell.Services.UPower).
  services.upower.enable = true;

  system.stateVersion = "24.11";
}
