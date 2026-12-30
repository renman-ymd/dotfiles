{ config, lib, pkgs, ... }:
let
  cfg = config.renman-ymd.kiosk;
in
{
  options.renman-ymd.kiosk = {
    enable = lib.mkEnableOption "one full-screen Firefox, which the power button turns on and off";
    url = lib.mkOption {
      type = lib.types.str;
      example = "https://www.crunchyroll.com/";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.kiosk.isNormalUser = true;

    programs.firefox = {
      enable = true;
      policies = {
        DisableTelemetry = true;
        DontCheckDefaultBrowser = true;
        EncryptedMediaExtensions.Enabled = true;
        OverrideFirstRunPage = "";
        OverridePostUpdatePage = "";
      };
    };

    services.cage = {
      enable = true;
      user = "kiosk";
      extraArguments = [ "-m" "last" "-s" ];
      program = pkgs.writeShellScript "kiosk" ''
        exec ${lib.getExe config.programs.firefox.finalPackage} --kiosk ${lib.escapeShellArg cfg.url}
      '';
    };

    systemd.services.cage-tty1.serviceConfig = {
      Restart = "always";
      RestartSec = 2;
    };

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.extraConfig = {
        "50-hdmi-first"."monitor.alsa.rules" = [{
          matches = [{ "node.name" = "~alsa_output.*hdmi.*"; }];
          actions.update-props."priority.session" = 3000;
        }];
        # The kiosk has no volume control, so the TV or amplifier sets it.
        "50-full-volume"."wireplumber.settings"."device.routes.default-sink-volume" = 1.0;
      };
    };
    security.rtkit.enable = true;

    services.logind.settings.Login = {
      HandlePowerKey = "ignore";
      HandlePowerKeyLongPress = "ignore";
      HandleLidSwitch = "ignore";
      HandleLidSwitchExternalPower = "ignore";
      HandleLidSwitchDocked = "ignore";
    };
    systemd.targets = lib.genAttrs [ "sleep" "suspend" "hibernate" "hybrid-sleep" ] (_: { enable = false; });

    services.acpid = {
      enable = true;
      powerEventCommands = "${config.systemd.package}/bin/systemctl start --no-block toggle-screen";
    };

    systemd.services.toggle-screen = {
      description = "Turn the kiosk and its screen on or off";
      serviceConfig.Type = "oneshot";
      # Laptops often send two ACPI events per press. The second one arrives
      # while this unit is still running, so systemd merges it.
      script = ''
        blank=/sys/class/graphics/fb0/blank
        if systemctl is-active --quiet cage-tty1; then
          systemctl stop cage-tty1
          if [ -w "$blank" ]; then echo 1 > "$blank"; fi
        else
          if [ -w "$blank" ]; then echo 0 > "$blank"; fi
          systemctl start cage-tty1
        fi
        sleep 2
      '';
    };
  };
}
