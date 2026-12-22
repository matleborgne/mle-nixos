{ config, lib, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

{

  options.mle.misc.headless.enable = lib.mkOption {
    description = "Machine without screen or keyboard : unattended boot, never sleeps";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.misc.headless.enable {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Boot sans intervention
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    boot = {
      loader.timeout = lib.mkDefault 2;
      plymouth.enable = lib.mkForce false;
      kernelParams = [ "panic=10" ];      # kernel panic : redémarre après 10 s
    };

    # Un disque de données absent ne doit pas bloquer le boot sur un
    # shell de secours que personne ne verra : on continue jusqu'à SSH
    systemd.enableEmergencyMode = false;

    # Système figé : le watchdog matériel redémarre la machine
    systemd.settings.Manager.RuntimeWatchdogSec = lib.mkDefault "60s";


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Jamais de veille
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    systemd.sleep.settings.Sleep = {
      AllowSuspend = false;
      AllowHibernation = false;
      AllowHybridSleep = false;
      AllowSuspendThenHibernate = false;
    };

    services.displayManager.gdm.autoSuspend = false;


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Wake-on-LAN (à activer aussi dans le BIOS)
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    networking.networkmanager.settings."connection-wol" = {
      match-device = "type:ethernet";
      "ethernet.wake-on-lan" = 64;        # 64 = magic packet
    };

  };
}
