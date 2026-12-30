{ config, lib, pkgs, ... }:
let
  cfg = config.renman-ymd.hosting;

  subordinateIds = uid: { start = uid * 65536; count = 65536; };

  # Processes under --network=host run as subordinate ids, not as the user.
  projectIds = lib.concatStringsSep ", " (lib.concatMap
    (project:
      let ids = subordinateIds project.uid;
      in [
        (toString project.uid)
        "${toString ids.start}-${toString (ids.start + ids.count - 1)}"
      ])
    (lib.attrValues cfg.projects));

  publicPorts = map (project: project.publicPort) (lib.attrValues cfg.projects);
in
{
  options.renman-ymd.hosting = {
    enable = lib.mkEnableOption "public servers, each isolated in its own user with rootless Podman";

    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "SSH keys that may log in as any project's user to deploy it.";
    };

    projects = lib.mkOption {
      default = { };
      description = ''
        Projects by name. Each gets a user of that name, whose containers cannot
        reach the home network. The project publishes its server on
        127.0.0.1:<port>, and Tailscale Funnel serves it to the internet.
      '';
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          uid = lib.mkOption {
            type = lib.types.ints.between 2000 2999;
          };
          port = lib.mkOption {
            type = lib.types.port;
          };
          publicPort = lib.mkOption {
            type = lib.types.enum [ 443 8443 10000 ];
            description = "Funnel accepts no other port.";
          };
          memoryMax = lib.mkOption {
            type = lib.types.str;
            default = "1G";
          };
        };
      });
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = lib.allUnique publicPorts;
      message = "renman-ymd.hosting: two projects share a publicPort.";
    }];

    virtualisation.podman = {
      enable = true;
      dockerCompat = true;
    };

    environment.systemPackages = [ pkgs.docker-compose ];

    users.users = lib.mapAttrs
      (_: project:
        let ids = subordinateIds project.uid;
        in {
          isNormalUser = true;
          inherit (project) uid;
          linger = true;
          subUidRanges = [{ startUid = ids.start; inherit (ids) count; }];
          subGidRanges = [{ startGid = ids.start; inherit (ids) count; }];
          openssh.authorizedKeys.keys = cfg.authorizedKeys;
        })
      cfg.projects;

    # Starts the containers whose restart policy is "always" after a reboot.
    systemd.user.services.podman-restart.wantedBy = [ "default.target" ];

    systemd.slices = lib.mapAttrs'
      (_: project: lib.nameValuePair "user-${toString project.uid}" {
        overrideStrategy = "asDropin";
        sliceConfig = {
          MemoryMax = project.memoryMax;
          CPUWeight = 20;
          IOWeight = 10;
          TasksMax = 2048;
        };
      })
      cfg.projects;

    # IOWeight only takes effect under bfq.
    boot.kernelModules = [ "bfq" ];
    services.udev.extraRules = ''
      ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/scheduler}="bfq"
    '';

    networking.nftables = {
      enable = true;
      tables.hosting = lib.mkIf (cfg.projects != { }) {
        family = "inet";
        content = ''
          chain output {
            type filter hook output priority filter;
            oifname "lo" accept
            ct direction reply accept
            meta skuid { ${projectIds} } jump project
          }

          chain project {
            ip daddr { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 255.255.255.255 } reject
            meta nfproto ipv6 reject
          }
        '';
      };
    };

    # The router's own resolver is on the home network. Containers take the
    # first resolver's refusal as final, so it must serve France: Quad9 stopped
    # on 2026-11-24.
    networking.nameservers = [ "1.1.1.1" "1.0.0.1" ];
    networking.dhcpcd.extraConfig = "nohook resolv.conf";

    services.tailscale = {
      enable = true;
      # Tailscale's resolver has an address that projects cannot reach.
      extraSetFlags = [ "--accept-dns=false" ];
    };

    systemd.services = lib.mapAttrs'
      (name: project: lib.nameValuePair "funnel-${name}" {
        description = "Public address of ${name}";
        after = [ "tailscaled.service" ];
        requires = [ "tailscaled.service" ];
        wantedBy = [ "multi-user.target" ];
        # The first attempts fail until someone logs in and approves Funnel. The
        # unit retries instead of failing, which would fail the whole switch.
        script = ''
          until timeout 60 ${lib.getExe config.services.tailscale.package} funnel --bg --https=${toString project.publicPort} http://127.0.0.1:${toString project.port}; do
            sleep 60
          done
        '';
        serviceConfig = {
          Type = "exec";
          RemainAfterExit = true;
          ExecStop = "-${lib.getExe config.services.tailscale.package} funnel --https=${toString project.publicPort} off";
        };
      })
      cfg.projects;
  };
}
