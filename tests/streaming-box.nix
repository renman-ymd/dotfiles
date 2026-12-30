# The home network is VLAN 1 (192.168.1.0/24) and the internet is VLAN 2,
# renumbered to a public documentation range.
{ config, ... }:
let
  inherit (config.node) pkgs;

  public = interface: address: { lib, ... }: {
    networking.interfaces.${interface}.ipv4.addresses = lib.mkForce [{ inherit address; prefixLength = 24; }];
  };
  webServer = {
    networking.firewall.allowedTCPPorts = [ 80 ];
    services.nginx = {
      enable = true;
      virtualHosts.default.locations."/".return = "200 reached";
    };
  };
  image = pkgs.dockerTools.buildImage {
    name = "localhost/example";
    tag = "latest";
    copyToRoot = [ pkgs.busybox pkgs.dockerTools.fakeNss ];
  };
  compose = pkgs.writeText "compose.yaml" ''
    services:
      web:
        image: localhost/example:latest
        pull_policy: never
        restart: always
        init: true
        command: sh -c "mkdir -p /www && echo hello > /www/index.html && httpd -f -p 8080 -h /www"
        ports: ["127.0.0.1:8001:8080"]
        depends_on: [db]
      db:
        image: localhost/example:latest
        pull_policy: never
        restart: always
        init: true
        command: sh -c "mkdir -p /www && echo rows > /www/index.html && httpd -f -p 5432 -h /www"
  '';
in
{
  name = "streaming-box";

  nodes.box = { lib, ... }: {
    imports = [ ../modules/nixos (public "eth2" "203.0.113.1") ];
    virtualisation = { vlans = [ 1 2 ]; memorySize = 3072; diskSize = 6144; cores = 2; };
    renman-ymd.kiosk = { enable = true; url = "about:blank"; };
    renman-ymd.hosting = {
      enable = true;
      projects.demo = { uid = 2001; port = 8001; publicPort = 443; };
    };
  };

  nodes.family = { imports = [ webServer ]; virtualisation.vlans = [ 1 ]; };
  nodes.internet = { imports = [ webServer (public "eth1" "203.0.113.9") ]; virtualisation.vlans = [ 2 ]; };

  testScript = { nodes, ... }: ''
    def demo(command):
        return f"su - demo -c 'export XDG_RUNTIME_DIR=/run/user/2001; {command}'"

    start_all()
    family.wait_for_unit("nginx")
    internet.wait_for_unit("nginx")
    box.wait_for_unit("multi-user.target")
    box.wait_for_unit("user@2001.service")
    family_ip = "${nodes.family.networking.primaryIPAddress}"

    with subtest("before the tailnet login, no service fails and Tailscale leaves DNS alone"):
        box.succeed("systemctl restart funnel-demo")
        box.succeed("systemctl is-active funnel-demo")
        box.wait_until_succeeds("tailscale debug prefs | grep '\"CorpDNS\": false'")
        assert box.succeed("systemctl --failed --no-legend").strip() == ""

    with subtest("the kiosk runs, and the power button turns it off and on"):
        box.wait_for_unit("cage-tty1.service")
        box.wait_until_succeeds("pgrep -u kiosk firefox")
        box.succeed("systemctl start toggle-screen")
        box.fail("systemctl is-active cage-tty1")
        box.fail("pgrep -u kiosk firefox")
        box.succeed("systemctl start toggle-screen")
        box.wait_for_unit("cage-tty1.service")
        box.wait_until_succeeds("pgrep -u kiosk firefox")

    with subtest("a Compose project answers on its port and reaches its database"):
        box.succeed(demo("podman load -i ${image}"))
        box.succeed("install -Dm644 -o demo ${compose} /home/demo/app/compose.yaml")
        box.succeed(demo("cd app && docker compose up -d"))
        box.wait_until_succeeds("curl -sf http://127.0.0.1:8001 | grep hello")
        box.wait_until_succeeds(demo("cd app && docker compose exec -T web wget -qO- http://db:5432 | grep rows"))

    with subtest("containers reach the internet but not the home network"):
        box.succeed(f"curl -sf -m 5 http://{family_ip}")
        for network in ["bridge", "host"]:
            run = f"podman run --rm --pull=never --network={network} localhost/example wget -T 5 -qO- http://"
            box.succeed(demo(run + "203.0.113.9") + " | grep reached")
            box.fail(demo(run + family_ip))

    with subtest("the memory limit covers the containers"):
        assert box.succeed("cat /sys/fs/cgroup/user.slice/user-2001.slice/memory.max").strip() == str(1024**3)
        pid = box.succeed(demo("podman inspect -f {{.State.Pid}} app-web-1")).strip()
        assert "/user-2001.slice/" in box.succeed(f"cat /proc/{pid}/cgroup")

    with subtest("the project comes back after a reboot"):
        box.shutdown()
        box.start()
        box.wait_until_succeeds("curl -sf http://127.0.0.1:8001 | grep hello")
        box.wait_for_unit("cage-tty1.service")
  '';
}
