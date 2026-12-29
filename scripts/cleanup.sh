#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Libère de la place disque
#   mle cleanup [jours]
#
# Ne touche jamais à tes fichiers, ni aux données des applications
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

garde=3            # versions toujours gardées, même anciennes
jours_logs=30      # les journaux servent au dépannage, gardés plus longtemps

aide() {
  cat <<EOF
Libère de la place disque

Usage : mle cleanup [jours]      (10 par défaut)

1. Versions   Supprime celles de plus de [jours], en garde toujours $garde
2. Store      Supprime ce qui ne sert plus, fusionne les fichiers identiques
3. Démarrage  Retire du menu les versions supprimées
4. Journaux   Supprime ceux de plus de $jours_logs jours
5. Flatpak    Supprime les runtimes inutilisés
6. Podman     Supprime les images sans nom, restes des anciens builds

Montre ce qui va partir et demande confirmation avant de commencer
EOF
}

case "${1:-}" in -h|--help|help) aide; exit 0 ;; esac

jours=${1:-10}
case "$jours" in *[!0-9]*) stop "nombre de jours attendu, reçu : $jours" ;; esac
command -v nh > /dev/null || stop "nh introuvable, il est installé par base.nix"

profil=/nix/var/nix/profiles/system    # version du prochain démarrage

titre() { echo; echo "── $1"; }
libre() { df --output=avail -B1 /nix | tail -n 1; }

# Une étape qui échoue n'empêche pas les suivantes
rates=()
etape() {
  local nom=$1; shift
  titre "$nom"
  "$@" || rates+=("$nom")
}

avant=$(libre)

# nh affiche son plan, puis demande confirmation. Un refus arrête tout ici
titre "Versions et store"
nh clean all --keep "$garde" --keep-since "${jours}d" --optimise --ask \
  || stop "nettoyage refusé ou interrompu, la suite n'a pas été lancée"

# nh ne met pas à jour le menu : il proposerait des versions supprimées,
# et leurs noyaux resteraient dans la partition de démarrage
etape "Menu de démarrage" sudo "$profil/bin/switch-to-configuration" boot

etape "Journaux" sudo journalctl --vacuum-time="${jours_logs}d"

if command -v flatpak > /dev/null; then
  etape "Flatpak (système)"     sudo flatpak uninstall --system --unused -y
  etape "Flatpak (utilisateur)" flatpak uninstall --user --unused -y
fi

# "image prune" seulement : "system prune" supprimerait les conteneurs arrêtés
if command -v podman > /dev/null; then
  etape "Podman (système)"     sudo podman image prune -f
  etape "Podman (utilisateur)" podman image prune -f
fi


# Le reste contient peut-être des choses utiles : seulement affiché
titre "Autres dossiers de plus de 1 Go, à toi de voir"
gros=$(sudo du -xsBM "$HOME"/.cache/* "$HOME"/.local/share/{Trash,containers} \
    /var/lib/{containers,docker,flatpak,libvirt/images} /var/log 2>/dev/null \
  | sort -rn | awk -F'\t' '$1 + 0 >= 1024 { printf "  %6.1f Go  %s\n", $1 / 1024, $2 }' || true)
echo "${gros:-  aucun}"

titre "Bilan"
awk -v a="$avant" -v b="$(libre)" \
  'BEGIN { printf "  %.1f Go libérés, %.1f Go libres\n", (b - a) / 2^30, b / 2^30 }'
if [ "${#rates[@]}" -gt 0 ]; then
  printf '  ! échec : %s\n' "${rates[@]}"
  exit 1
fi
