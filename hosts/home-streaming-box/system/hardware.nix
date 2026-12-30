{ pkgs, ... }: {
  boot = {
    loader.systemd-boot = {
      enable = true;
      configurationLimit = 10;
    };
    loader.efi.canTouchEfiVariables = true;
    initrd.availableKernelModules = [ "xhci_pci" "ahci" "usb_storage" "sd_mod" ];
    kernelModules = [ "kvm-intel" ];
    # The GeForce 940M drives no output.
    blacklistedKernelModules = [ "nouveau" ];
    # The firmware announces a TPM that its driver cannot claim. systemd would
    # wait 90 s for it in the initrd, then 90 s again after it.
    kernelParams = [ "systemd.tpm2_wait=0" ];
  };

  hardware = {
    enableRedistributableFirmware = true;
    cpu.intel.updateMicrocode = true;
    graphics.extraPackages = [ pkgs.intel-media-driver ];
  };

  zramSwap.enable = true;
}
