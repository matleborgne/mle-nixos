{ config, lib, pkgs, ... }:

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
  networking.hostName = "nix-ridge";

  # Testing kernel because of new hardware
  boot.kernelPackages = pkgs.linuxPackages_zen;



  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 2- Activation of mle.modules
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  mle = {

    core.kernel-gaming.enable = true;

    apps = {
      firefox.enable = true;      
    };

    bundles = {
      gaming.enable = true;
    };

    desktop = {
      kde.gamestation.enable = true;
    };

    secrets = {
      hardware-nix-ridge.enable = true;
      hm-gamestation.enable = true;
    };
    
  };


  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 3- Modification of mle.module (through lib.mkForce)
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  system.stateVersion = lib.mkForce "25.05";

  boot.initrd.kernelModules = [ "xpad" ];

  users.users.gamestation = {
    isNormalUser = true;
    extraGroups = [ "udev" "users" "video" "wheel" "input" "networkmanager" ];
  };


  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # 4- Activation of reproductible secrets (through sops)
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  mle.apps.sops-sync.enable = true;
  mle.apps.sops-autoparse = {
    enable = true;
    files.gamestation = {
      file = ../sops/gamestation.yaml;
      owner = "gamestation";
    };
  };
  
}
