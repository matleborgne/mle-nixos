{ lib, prive, ... }:

# Données privées, lues par Nix pendant le rebuild.
# Sur GitHub : prive/prive.json, un exemple vide.
# En vrai    : scripts/rebuild.sh le remplace par sops/prive-<role>.yaml déchiffré

{
  # Une config construite avec l'exemple ne doit jamais être installée
  system.preSwitchChecks = lib.mkIf (prive.exemple or false) {
    donneesPrivees = ''
      echo "STOP : construit sans tes données privées, utilise scripts/rebuild.sh" >&2
      exit 1
    '';
  };
}
