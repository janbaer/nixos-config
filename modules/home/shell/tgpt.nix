{ config
, lib
, pkgs
, ...
}:
with lib;
let
  cfg = config.modules.shell.tgpt;
in
{
  options.modules.shell.tgpt.enable = mkEnableOption "tgpt CLI AI chat tool";

  config = mkIf cfg.enable {
    home.packages = [ pkgs.tgpt ];

    home.shellAliases = {
      tgpt = "tgpt --provider=gemini --model=gemini-3.1-flash-lite-preview --key=$GEMINI_API_KEY";
    };
  };
}
