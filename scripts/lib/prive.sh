# shellcheck shell=bash
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Partie commune des scripts qui lisent la config avec les données privées
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
#
# À inclure avec "source". Fournit :
#   $flake, $sops        dossiers du dépôt et des fichiers sops
#   verifie_role <role>  s'arrête si roles/<role>.nix n'existe pas
#   role_local           role de cette machine, d'après son nom
#   charge_prive <role>  déchiffre, puis fait pointer $flake vers une copie
#                        temporaire du dépôt, avec les vraies données dans prive/

depot=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )/../.." && pwd )
flake=$depot
sops=${SOPS_DIR:-$depot/sops}

# "nix shell" n'est pas activé par défaut sur l'ISO d'installation
export NIX_CONFIG="${NIX_CONFIG:-}"$'\n'"extra-experimental-features = nix-command flakes"

stop() { echo "STOP : $*" >&2; exit 1; }

dossiers_prive=()
nettoie_prive() { [ "${#dossiers_prive[@]}" -eq 0 ] || rm -rf -- "${dossiers_prive[@]}"; }
trap nettoie_prive EXIT

liste_roles() {
  local f
  for f in "$flake"/roles/*.nix; do basename "$f" .nix; done
}

verifie_role() {
  [ -e "$flake/roles/$1.nix" ] && return
  echo "STOP : le rôle \"$1\" n'existe pas" >&2
  echo "Rôles : $(liste_roles | tr '\n' ' ')" >&2
  exit 1
}

# nix-ex5 -> ex5
role_local() {
  local nom
  nom=$(cat /proc/sys/kernel/hostname)
  echo "${nom#nix-}"
}

# dechiffre_prive <nom> <sortie> : sops/prive-<nom>.yaml -> JSON
dechiffre_prive() {
  local fichier="$sops/prive-$1.yaml"
  [ -e "$fichier" ] || stop "$fichier introuvable"

  if [ -r "$HOME/.config/sops/age/keys.txt" ]; then
    # Avec ta clé personnelle
    nix shell nixpkgs#sops -c \
      sops decrypt --output-type json "$fichier" > "$2"
  else
    # Avec la clé SSH de la machine
    # shellcheck disable=SC2024
    sudo nix shell nixpkgs#sops nixpkgs#ssh-to-age -c sh -c '
      SOPS_AGE_KEY=$(ssh-to-age -private-key -i /etc/ssh/ssh_host_ed25519_key) \
        sops decrypt --output-type json "$1"' sh "$fichier" > "$2"
  fi
}

# Déchiffre la machine, puis ce qu'elle inclut. Les secrets restent chiffrés
# Les commandes nix utilisent ensuite $flake comme d'habitude. Une copie plutôt
# que --override-input, qui affiche un avertissement sur flake.lock à chaque fois
charge_prive() {
  local copie tmp nom noms
  copie=$(mktemp -d)                  # lisible par toi seul
  dossiers_prive+=("$copie")
  mkdir -p "$copie/depot/prive"
  cp -a "$depot/." "$copie/depot/"
  tmp=$copie/depot/prive

  dechiffre_prive "$1" "$tmp/prive.json"
  noms=$(nix shell nixpkgs#jq -c jq -r '.inclure // [] | .[]' "$tmp/prive.json")
  for nom in $noms; do
    dechiffre_prive "$nom" "$tmp/prive-$nom.json"
  done

  # Ces données finissent lisibles dans /nix/store
  if grep -qE "PRIVATE KEY-----|AGE-SECRET-KEY" "$tmp"/*.json; then
    stop "clé privée trouvée dans un fichier prive-*.yaml : range-la dans un fichier de secrets"
  fi

  cp "$sops"/*.yaml "$tmp/"
  # shellcheck disable=SC2034
  prive=()                            # plus rien à ajouter aux commandes
  flake=$copie/depot
}
