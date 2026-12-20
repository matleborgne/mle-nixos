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

    systemd.user.slices.encodage = {
      description = "Encodages vidéo (priorité basse, RAM limitée)";
      sliceConfig = {
        CPUWeight = "idle";
        MemoryHigh = "46G";   # au-delà : ralentissement et récupération de mémoire
        MemoryMax  = "48G";   # plafond strict
      };
    };

    environment.systemPackages = with pkgsUnstable; [
   
      ab-av1
      svt-av1                # SvtAv1EncApp, pour av1an et les tests
      (av1an.override { withSvtav1 = true; withVmaf = true; })  # attention : withSvtav1 est à false par défaut
      vapoursynth vapoursynth-mvtools vapoursynth-bestsource

      # Wrapper qui permet de lancer "enc ab-av1 ..." qui limite l'utilisation CPU
      # pour un usage fluide desktop pendant l'encodage
      (writeShellScriptBin "enc" ''
        exec ${systemd}/bin/systemd-run --user --scope --quiet --slice=encodage.slice \
          ${util-linux}/bin/taskset -c 0-13,16-29 ${util-linux}/bin/chrt --idle 0 "$@"
      '')
      
    ] ++ lib.optional (builtins.pathExists ../../secrets/scripts/encode-hdr.sh)
      (writeShellApplication {
        name = "encode-hdr";              # nom de la commande
        runtimeInputs = [ ab-av1 jq util-linux coreutils gawk vapoursynth ];
        text = builtins.replaceStrings
          [ "@bestsource@" "@mvtools@" ]
          [ "${vapoursynth-bestsource}/lib/vapoursynth/bestsource.so"
            "${vapoursynth-mvtools}/lib/vapoursynth/libmvtools.so" ]
          (builtins.readFile ../../secrets/scripts/encode-hdr.sh);
      });

  };  
}


