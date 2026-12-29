#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Rebuild avec les données privées
#   mle rebuild <role> [action] [options de nixos-rebuild]
#
# Actions : switch (défaut), boot, test, build, dry-activate...
#           install : première installation, système monté sur /mnt
#
# Lit sops/prive-<role>.yaml, puis un sops/prive-<nom>.yaml
# pour chaque nom de sa liste "inclure"
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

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
  mle rebuild ex5
  mle rebuild ex5 boot
  mle rebuild ex5 build --show-trace

Sans ce script
  nix flake update                        Met à jour flake.lock
  sudo nixos-rebuild switch --rollback    Revient à la version précédente
EOF
}

case "${1:-}" in ""|-h|--help|help) aide; exit 0 ;; esac

role=$1
action=${2:-switch}
options=("${@:3}")

verifie_role "$role"
charge_prive "$role"

# Rebuild, en remplaçant l'exemple de GitHub
cible=(--flake "$flake#$role" "${prive[@]}" "${options[@]}")

case "$action" in
  install)                      sudo nixos-install "${cible[@]}" ;;
  repl)                         stop "utilise plutôt : mle repl $role" ;;
  build|dry-build|build-vm)     nixos-rebuild "$action" "${cible[@]}" ;;   # rien à installer
  *)                            sudo nixos-rebuild "$action" "${cible[@]}" ;;
esac
