{
  config,
  lib,
  inputs,
  system,
  ...
}:
with lib;
let
  cfg = config.modules.desktop.claude-desktop;
in
{
  options.modules.desktop.claude-desktop.enable = mkEnableOption "Claude Desktop";

  config = mkIf cfg.enable {
    # Not claude-desktop-fhs: in its sandbox sudo and parts of /etc are missing in
    # Claude Code sessions. Only that variant brings QEMU for local Cowork VMs.
    home.packages = [ inputs.claude-desktop.packages.${system}.claude-desktop ];
  };
}
