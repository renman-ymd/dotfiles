# Streaming box

A NixOS kiosk on the family's projector that also hosts small public servers. The power button turns the kiosk and its screen on or off; the servers keep running.

The commands below are for Nushell on the Air, once `renman-ymd.nix` provides `jj-flake`.

## Install

This erases the whole of `/dev/sda`. Check the disk's name with `lsblk` first.

1. Make sure the box runs a Linux whose kernel supports kexec (`grep KEXEC= /boot/config-*` on the box prints `CONFIG_KEXEC=y`), or boot it from a NixOS installer. antiX's kernel has no kexec.
2. Give it a wired connection, and a login that accepts the Air's key and is root or has passwordless `sudo`.
3. From the Air, replacing the login and address. Leave out `-i`: it fails with a key that has a passphrase.

   ```nu
   nix run nixpkgs#nixos-anywhere -- --flake $"(jj-flake)#home-streaming-box" --ssh-option IdentitiesOnly=yes --target-host admin@192.168.0.20
   ```

4. Forget the box's previous host key: `ssh-keygen -R <address>`.

5. Set the console password: `ssh -t root@<address> passwd renman-ymd`.
6. Join the tailnet: `ssh -t root@<address> tailscale up --accept-dns=false`.
7. Allow public addresses, by opening the link this prints: `ssh -t root@<address> tailscale funnel --bg --https=443 http://127.0.0.1:8001`.
8. In the Tailscale admin console, disable key expiry for the box. Otherwise the public addresses stop when the key expires.

## Change the configuration

```nu
nix run nixpkgs#nixos-rebuild-ng -- switch --flake $"(jj-flake)#home-streaming-box" --target-host root@home-streaming-box
```

The box also upgrades itself to `main` every night at 04:00, and restarts when the kernel changed.

## Add a project

Add an entry to `renman-ymd.hosting.projects` in `system/default.nix` with an unused `uid`, `port` and `publicPort`. Three public ports exist, so three projects can be public at once. Port 443 gives the shortest address: `https://home-streaming-box.<tailnet>.ts.net`.

## Deploy a project

Copy the project to its user, then start it with Compose:

```nu
rsync -a --exclude .git --exclude .jj --exclude node_modules ./ demo@home-streaming-box:app/
ssh demo@home-streaming-box "cd app && docker compose up -d --build"
```

The Compose file needs:

- the server published on the project's port, on the loopback address only: `ports: ["127.0.0.1:8001:3000"]`;
- the database without `ports`, since the server reaches it by its service name;
- a named volume for the database's data;
- `restart: always` on every service, because other policies do not survive a reboot.

`docker` is Podman here, running without root. Containers reach the internet but not the home network, and all of a project's containers share its `memoryMax`.

## Remove a project

Run `docker compose down --volumes` as its user, remove its entry, switch, then delete `/home/<project>` on the box.
