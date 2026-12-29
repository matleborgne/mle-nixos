#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Rebuild avec les données privées
#   ./scripts/rebuild.sh <role> [action] [options de nixos-rebuild]
#
# Actions : switch (défaut), boot, test, build, dry-activate...
#           install : première installation, système monté sur /mnt
#
# Lit sops/prive-<role>.yaml, puis un sops/prive-<nom>.yaml
# pour chaque nom de sa liste "inclure"
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

flake=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )/.." && pwd )
sops=${SOPS_DIR:-$flake/sops}

aide() {
  local f nom etat
  cat <<EOF
Rebuild NixOS avec les données privées de sops/

Usage : mle rebuild <role> [action] [options de nixos-rebuild]

Actions
  switch         Installe et active tout de suite (par défaut)
  boot           Installe, activé au prochain redémarrage
  test           Active sans l'ajouter au menu de démarrage
  build          Construit seulement, résultat dans ./result
  dry-activate   Montre ce qui serait redémarré, sans rien changer
  install        Première installation, système monté sur /mnt

Rôles
EOF
  for f in "$flake"/roles/*.nix; do
    nom=$(basename "$f" .nix)
    etat=""
    [ -e "$sops/prive-$nom.yaml" ] || etat="(sops/prive-$nom.yaml absent)"
    printf '  %-14s %s\n' "$nom" "$etat"
  done
  cat <<EOF

Exemples
  rebuild.sh ex5
  rebuild.sh ex5 boot
  rebuild.sh ex5 build --show-trace

Sans ce script
  nix flake update                        Met à jour flake.lock
  sudo nixos-rebuild switch --rollback    Revient à la version précédente
EOF
}

case "${1:-}" in ""|-h|--help|help) aide; exit 0 ;; esac

role=$1
action=${2:-switch}
options=("${@:3}")

if [ ! -e "$flake/roles/$role.nix" ]; then
  echo "STOP : le rôle \"$role\" n'existe pas" >&2
  echo "Lance rebuild.sh sans argument pour voir la liste" >&2
  exit 1
fi

# "nix shell" n'est pas activé par défaut sur l'ISO d'installation
export NIX_CONFIG="${NIX_CONFIG:-}"$'\n'"extra-experimental-features = nix-command flakes"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# dechiffrer <nom> <sortie> : sops/prive-<nom>.yaml -> JSON
dechiffrer() {
  local fichier="$sops/prive-$1.yaml"
  [ -e "$fichier" ] || { echo "STOP : $fichier introuvable" >&2; exit 1; }

  if [ -r "$HOME/.config/sops/age/keys.txt" ]; then
    # Avec ta clé personnelle
    nix shell nixpkgs#sops -c \
      sops decrypt --output-type json "$fichier" > "$2"
  else
    # Avec la clé SSH de la machine
    sudo nix shell nixpkgs#sops nixpkgs#ssh-to-age -c sh -c '
      SOPS_AGE_KEY=$(ssh-to-age -private-key -i /etc/ssh/ssh_host_ed25519_key) \
        sops decrypt --output-type json "$1"' sh "$fichier" > "$2"
  fi
}

# 1. Déchiffre les données lues par Nix : la machine, puis ce qu'elle inclut
dechiffrer "$role" "$tmp/prive.json"
noms=$(nix shell nixpkgs#jq -c jq -r '.inclure // [] | .[]' "$tmp/prive.json")
for nom in $noms; do
  dechiffrer "$nom" "$tmp/prive-$nom.json"
done

# 2. Ajoute les secrets, toujours chiffrés, pour sops-nix
cp "$sops"/*.yaml "$tmp/"

# 3. Rebuild, en remplaçant l'exemple de GitHub
cible=(--flake "$flake#$role" --override-input prive "path:$tmp" "${options[@]}")

case "$action" in
  install)                      sudo nixos-install "${cible[@]}" ;;
  build|dry-build|build-vm)     nixos-rebuild "$action" "${cible[@]}" ;;   # rien à installer
  *)                            sudo nixos-rebuild "$action" "${cible[@]}" ;;
esac
