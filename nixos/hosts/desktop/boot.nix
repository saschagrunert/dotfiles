{ pkgs, ... }:
{
  boot = {
    kernelPackages = pkgs.linuxPackages_latest;
    initrd = {
      availableKernelModules = [
        "ahci"
        "nvme"
        "sd_mod"
        "usbhid"
        "usb_storage"
        "xhci_pci"
      ];
      # amdgpu stays out of the initrd: it would pull in 38M of firmware for
      # every AMD GPU generation, and the 196M ESP then fits only one kernel.
      kernelModules = [ "dm-snapshot" ];
      luks.devices = {
        crypted = {
          device = "/dev/disk/by-uuid/8696c19a-d6f5-49f3-85f3-14ffcad011fa";
          allowDiscards = true;
          bypassWorkqueues = true;
        };
      };
    };
    kernel.sysctl = {
      "vm.swappiness" = 10;
      "vm.vfs_cache_pressure" = 50;
    };
    kernelModules = [
      "kvm-amd"
      # Motherboard fan and voltage sensors (Nuvoton NCT6799D)
      "nct6775"
    ];
    tmp.useTmpfs = true;
    # Compressed cache in front of the swap partition
    zswap.enable = true;
    loader = {
      timeout = 6;
      efi.canTouchEfiVariables = true;
      grub = {
        # Keep only the current generation to save disk space
        configurationLimit = 1;
        enable = true;
        efiSupport = true;
        device = "nodev";
        useOSProber = true;
      };
    };
  };
}
