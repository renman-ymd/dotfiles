{ config, lib, pkgs, lixpkg, ... }: {
  options.renman-ymd.nix = {
    enable = lib.mkEnableOption "Lix, the nix settings and the re-signed nix-daemon";
    linuxBuilder.enable = lib.mkEnableOption "a NixOS VM that builds this Mac's Linux derivations";
  };

  config = lib.mkIf config.renman-ymd.nix.enable {
    # Use Lix as the Nix implementation
    nix.package = lixpkg;

    # Garbage collection deletes store .app bundles, which macOS App Management
    # only allows for grantees. The check is attributed to nix-daemon (launchd
    # starts it, so no terminal grant applies), and the store binary is ad-hoc
    # signed, so a grant would die with every Lix update. Run the daemon from a
    # nix-selfsign-signed copy at a fixed, root-owned path instead and grant
    # App Management to /usr/local/libexec/nix-resigned/nix once.
    # Signing runs as root, so the nix-selfsign identity must also be in the
    # System keychain. Without it the copy stays ad-hoc signed (daemon works,
    # GC of .app bundles does not) and activation retries next switch.
    # The nix-daemon symlink mirrors the store layout: Lix is a multi-call
    # binary that dispatches on argv[0].
    # Side effect of the static path: Lix bumps no longer change the plist, so
    # the script restarts the daemon itself when it swaps the binary.
    launchd.daemons.nix-daemon.command =
      lib.mkForce "/usr/local/libexec/nix-resigned/nix-daemon";

    system.activationScripts.extraActivation.text = ''
      nixDaemonDir=/usr/local/libexec/nix-resigned
      srcBin="${config.nix.package}/bin/nix"
      if [ "$(cat "$nixDaemonDir/nix.src" 2>/dev/null)" != "$srcBin" ]; then
        echo "installing re-signed nix-daemon..." >&2
        mkdir -p "$nixDaemonDir"
        chown root:wheel "$nixDaemonDir"
        chmod 755 "$nixDaemonDir"
        cp -f "$srcBin" "$nixDaemonDir/nix.tmp"
        chmod 755 "$nixDaemonDir/nix.tmp"
        if /usr/bin/codesign --force --preserve-metadata=entitlements \
             --identifier nix --keychain /Library/Keychains/System.keychain \
             --sign nix-selfsign "$nixDaemonDir/nix.tmp"; then
          echo "$srcBin" > "$nixDaemonDir/nix.src.tmp"
        else
          echo "warning: nix-selfsign not usable from the System keychain;" \
            "nix-daemon stays ad-hoc signed" >&2
          rm -f "$nixDaemonDir/nix.src"
        fi
        mv -f "$nixDaemonDir/nix.tmp" "$nixDaemonDir/nix"
        ln -sfn nix "$nixDaemonDir/nix-daemon"
        if [ -e "$nixDaemonDir/nix.src.tmp" ]; then
          mv -f "$nixDaemonDir/nix.src.tmp" "$nixDaemonDir/nix.src"
        fi
        launchctl kickstart -k system/org.nixos.nix-daemon 2> /dev/null || true
      fi
    '';

    # Channels put root's channel directory on NIX_PATH, and nix-env warns on every
    # switch when it doesn't exist. <nixpkgs> resolves to the flake's nixpkgs.
    nix.channel.enable = false;

    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      trusted-users = [ "@admin" "renman-ymd" ];

      # Lix binary cache – avoids building from source because of failing test
      extra-substituters = [ "https://cache.lix.systems" ];
      extra-trusted-public-keys = [ "cache.lix.systems:aBnZUw8zA7H35Cz2RyKFVs3H4PlGTLawyY5KRbvJR8o=" ];

      # Preserved settings from Lix installer-generated nix.conf
      always-allow-substitutes = true;
      max-jobs = "auto";
      bash-prompt-prefix = "(nix:$name) ";
      extra-nix-path = [ "nixpkgs=flake:nixpkgs" ];
    };

    # A NixOS VM on Apple's Virtualization.framework that nix-daemon builds Linux
    # derivations on over SSH: aarch64-linux natively, and x86_64-linux through
    # Rosetta, which must stay installed or the VM refuses to start. It boots on
    # the first build and stops after 10 idle minutes, with 3 GiB of RAM while it
    # runs and up to 20 GiB of disk under /var/lib/linux-builder. Its image
    # comes from cache.nixos.org only while nix.linux-builder.config stays
    # unset: changing it means building the builder itself on a Linux builder.
    nix.linux-builder = {
      enable = config.renman-ymd.nix.linuxBuilder.enable;
      package = pkgs.darwin.linux-builder-vz;
      systems = [ "aarch64-linux" "x86_64-linux" ];
    };

    # Nix-built OpenSSL falls back to the CA bundle in root's default profile,
    # which nix-darwin never updates, whenever NIX_SSL_CERT_FILE is unset.
    # envVariables is applied by launchctl setenv at switch time only and is
    # lost at logout, so the Emacs agent also sets the variable itself.
    launchd.user.envVariables.NIX_SSL_CERT_FILE = config.environment.variables.NIX_SSL_CERT_FILE;
    security.sudo.extraConfig = ''
      Defaults:root,%admin env_keep+=NIX_SSL_CERT_FILE
    '';
  };
}
