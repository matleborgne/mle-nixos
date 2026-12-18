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
  
    # Simple : Ollama en Vulkan, pour Gemma 4 et les modèles « prêts à l'emploi »
    #services.ollama = {
    #  enable = true;
    #  package = pkgsUnstable.ollama-vulkan;
    #};
  
    # Avancé : llama.cpp en Vulkan, pour les gros MoE comme Qwen3.8-Flash-Next
    services.llama-cpp = {
      enable = true;
      package = pkgs.llama-cpp-vulkan;
      port = 8081;  # évite le conflit avec Open WebUI sur 8080
      model = "/var/ai/models/UD-IQ4_XS/Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00004.gguf";
      extraFlags = [
        "--n-cpu-moe" "30"   # experts des 30 premières couches en RAM
        "-c" "32768"         # taille du contexte
        "--jinja"
      ];
    };
  
    services.open-webui.enable = true;  # interface sur http://localhost:8080
    
  };
}
