{ config, lib, pkgs, ... }:
let
  cfg = config.renman-ymd.nix;
in
{
  options.renman-ymd.nix = {
    enable = lib.mkEnableOption "Nushell commands that update and switch to this flake";
    flakeDirectory = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.configHome}/nix-darwin";
      description = "The jj repository that holds this flake.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.nushell.extraConfig = lib.mkAfter (lib.concatStringsSep "\n" (
      [
        (builtins.replaceStrings
          [ "@flakeDirectory@" ]
          [ cfg.flakeDirectory ]
          (builtins.readFile ./config.nu))
      ]
      ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin (builtins.readFile ./switch.darwin.nu)
    ));
  };
}
