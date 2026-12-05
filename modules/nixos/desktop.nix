{ config, lib, ... }:
with lib;
let
  cfg = config.modules.desktop;
in
{
  options.modules.desktop = {
    enable = mkEnableOption "Hyprland desktop with GDM and UWSM";
    hardware.enable = mkEnableOption "Audio, bluetooth and USB drive mounting for a physical machine";
  };

  config = mkMerge [
    (mkIf cfg.enable {
      services.displayManager.gdm.enable = true;
      services.displayManager.defaultSession = "hyprland-uwsm";

      programs.hyprland = {
        enable = true;
        withUWSM = true;
      };

      services.gnome.sushi.enable = true;
    })

    (mkIf cfg.hardware.enable {
      # No blueman: the Noctalia bar widget opens a full BlueZ panel
      # (scan/pair/connect/trust), and OBEX file transfer is unused.
      hardware.bluetooth.enable = true;

      services.gvfs.enable = true;
      services.udisks2.enable = true;

      security.rtkit.enable = true;
      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
      };
    })
  ];
}
