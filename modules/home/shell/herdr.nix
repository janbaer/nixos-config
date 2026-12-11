{ config
, lib
, pkgs
, ...
}:
with lib;
let
  cfg = config.modules.shell.herdr;
in
{
  options.modules.shell.herdr.enable = mkEnableOption "herdr CLI tool";

  config = mkIf cfg.enable {
    home.packages = [ pkgs.herdr ];

    xdg.configFile."herdr/config.toml".source = ./files/herdr/config.toml;
  };
}
