{ config, lib, pkgs, self, prive, sopsDir, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# ROLES
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# 1- Change base.nix config defined by "lib.mkDefault",
# 2- Activate modules by mle.module.enable = true,

# 3- Note it is possible to override config present in some module
# To do that, use "lib.mkForce"

{

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 1- Modification of base.nix (defined by lib.mkDefault)
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  # Hostname
  networking.hostName = "nix-ex5";

  # Kernel is buggy now
  boot.kernelPackages = pkgs.linuxPackages_zen; 

  #programs.av1-gtk4.enable = true;
  programs.banquise.enable = true;

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 2- Activation of mle.modules
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  mle = {

    apps = {
      android-emul.enable = true;
      mle-cli.enable = true;
      codium.enable = true;
      ddcutil.enable = true;
      firefox.enable = true;
      jellyfin.enable = true;
      logitech.enable = true;
      thunderbird.enable = true;      
      video-downloader.enable = true; 
      podman.enable = true;
      openrgb.enable = true;
      #local-ai.enable = true;
    };

    bundles = {
      datapro.enable = true;
      development.enable = true;
      gaming.enable = true;
      multimedia.enable = true;
      office.enable = true;
      videopro.enable = true;
    };

    containers.podman = {
      firefox-arch = { enable = true; vpn = true; };
      freefilesync-tumble.enable = true;
    };

    desktop.gnome.mleborgne.enable = true;

    flatpaks.kdenlive.enable = true;

    hardware.iphone.enable = true;

    misc = {
      av1.enable = true;
      amdcpu-undervolt.enable = true;
      amdgpu-undervolt.enable = true;
      libvirt.enable = true;
      libvirt-vms.enable = true;
      pci-passthrough.enable = true;
      sshfs.enable = true;
    };

    services = {
      system-gocryptfs.enable = true;
      user-fstab-mount.enable = true;
    };

    secrets = {
      libvirt-vm103.enable = true;
      libvirt-vm201.enable = true;
      libvirt-vm202.enable = true;
    };
    
  };


  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 3- Modification of mle.module (through lib.mkForce)
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  # Example with force bluetooth disabled
  # Bad example because here we disable a full module, so we could do
  # mle.bluetooth.enable = lib.mkForce false;
  #hardware.bluetooth.enable = lib.mkForce false;

  # Works better for example with a gsettings parameter to override (font size, etc.)


  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 4- Activation of reproductible secrets (through sops)
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  mle.apps.sops-sync.enable = true;
  mle.apps.sops-autoparse = {
    enable = true;
    files.mleborgne = {
      file = "${sopsDir}/mleborgne.yaml";
      owner = "mleborgne";
    };
  };

  mle.misc.polkit-units = {
    enable = true;
    users = prive.polkit or { };
  };

}
