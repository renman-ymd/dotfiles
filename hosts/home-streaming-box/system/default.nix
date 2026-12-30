{ lib, pkgs, ... }:
let
  adminKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOSxDE7qE7JVIwGuxRgHLZQhOzETg40vLHmNysUfNDg+ renaud.manet@epitech.eu"
  ];
in
{
  imports = [
    ../../../modules/nixos
    ./hardware.nix
    ./disk.nix
  ];

  renman-ymd.kiosk = {
    enable = true;
    url = "https://www.crunchyroll.com/";
  };

  renman-ymd.hosting = {
    enable = true;
    authorizedKeys = adminKeys;
    projects.demo = {
      uid = 2001;
      port = 8001;
      publicPort = 443;
    };
  };

  networking.hostName = "home-streaming-box";

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Deploys log in as root; renman-ymd is for the console and for sudo.
  users.users.root.openssh.authorizedKeys.keys = adminKeys;
  users.users.renman-ymd = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = adminKeys;
  };

  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "fr_FR.UTF-8";
  console.keyMap = "fr";
  services.cage.environment.XKB_DEFAULT_LAYOUT = "fr";

  system.autoUpgrade = {
    enable = true;
    flake = "github:renman-ymd/dotfiles#home-streaming-box";
    dates = "04:00";
    allowReboot = true;
    rebootWindow = { lower = "03:00"; upper = "06:00"; };
  };

  nix = {
    package = pkgs.lix;
    settings.experimental-features = [ "nix-command" "flakes" ];
    channel.enable = false;
    gc = {
      automatic = true;
      options = "--delete-older-than 30d";
    };
  };

  documentation.enable = lib.mkDefault false;

  nixpkgs.hostPlatform = "x86_64-linux";
  system.stateVersion = "27.05";
}
