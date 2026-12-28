{ lib, prive, ... }:

# Données privées, lues par Nix pendant le rebuild.
# Sur GitHub : prive/prive.json, un exemple vide.
# En vrai    : scripts/rebuild.sh le remplace par sops/prive-<role>.yaml déchiffré

{
  config = lib.mkMerge [

    # Tout ce qui est sous "nixos:" dans prive-<role>.yaml devient de la config
    (prive.nixos or { })

    # Une config construite avec l'exemple ne doit jamais être installée
    (lib.mkIf (prive.exemple or false) {
      system.preSwitchChecks.donneesPrivees = ''
        echo "STOP : construit sans tes données privées, utilise scripts/rebuild.sh" >&2
        exit 1
      '';
    })

  ];
}
