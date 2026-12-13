{ config, lib, pkgsUnstable, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

{

  options.mle.misc.av1.enable = lib.mkOption {
    description = "Configure av1 for smooth encoding";
    type = lib.types.bool;
    default = false;
  };
  
  config = lib.mkIf config.mle.misc.av1.enable {
  
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Misc configuration
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    environment.systemPackages = with pkgsUnstable; [
      ab-av1
      svt-av1                # SvtAv1EncApp, pour av1an et les tests
      (av1an.override { withSvtav1 = true; withVmaf = true; })  # attention : withSvtav1 est à false par défaut

      # Wrapper qui permet de lancer "enc ab-av1 ..." qui limite l'utilisation CPU
      # pour un usage fluide desktop pendant l'encodage
      (writeShellScriptBin "enc" ''
        exec ${util-linux}/bin/taskset -c 0-13,16-29 ${coreutils}/bin/nice -n 19 "$@"
      '')
    ];

  };  
}


