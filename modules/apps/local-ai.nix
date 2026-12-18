{ lib, config, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

{

  options.mle.apps.local-ai.enable = lib.mkOption {
    description = "Configure local-ai app";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.apps.local-ai.enable {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  
    services.llama-cpp = {
      enable = true;
      package = pkgs.llama-cpp-vulkan;
      port = 8081;
      model = "/var/ai/models/UD-IQ4_XS/Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf";
      extraFlags = [
        "--cpu-moe"   # experts des 30 premières couches en RAM
        "-c" "8192"   # taille du contexte
        "--jinja"
      ];
    };

    systemd.services.llama-cpp = {
      serviceConfig.CacheDirectory = "llama-cpp";
      environment.XDG_CACHE_HOME = "/var/cache/llama-cpp";
    };
  
    services.open-webui.enable = true;  # interface sur http://localhost:8080
    
  };
}
