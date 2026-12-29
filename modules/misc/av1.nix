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

    # ffmpeg réservé à scripts/encode-av1.sh : même version de SVT-AV1 que
    # SvtAv1EncApp plus bas. Le ffmpeg du reste du système ne change pas.
    environment.etc."encode-av1/bin".source = "${lib.getBin pkgsUnstable.ffmpeg-full}/bin";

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
      
    ];

  };  
}
