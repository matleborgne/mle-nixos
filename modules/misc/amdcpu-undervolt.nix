{ config, lib, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

{

  options.mle.misc.amdcpu-undervolt.enable = lib.mkOption {
    description = "Configure amdcpu-undervolting";
    type = lib.types.bool;
    default = false;
  };
  
  config = lib.mkIf config.mle.misc.amdcpu-undervolt.enable {
  
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Misc configuration
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    boot.kernelPackages = (lib.mkForce pkgs.linuxPackages_zen.extend (kfinal: kprev: {
      ryzen-smu = kprev.ryzen-smu.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          sed -i 's|#include "smu.h"|#include <asm/cpuid/api.h>\n#include "smu.h"|' smu.c
          grep -q 'asm/cpuid/api.h' smu.c || { echo "patch cpuid non appliqué"; exit 1; }
        '';
      });
    }));
    
    hardware.cpu.amd.ryzen-smu.enable = true;
    
    environment.systemPackages = [
      (pkgs.mprime.overrideAttrs (old: {
        src = old.src.overrideAttrs {
          urls = [ "https://www.mersenne.org/download/software/v31/31.04/p95v3104b02.source.zip" ];
        };
      }))
    ];


  };  
}
