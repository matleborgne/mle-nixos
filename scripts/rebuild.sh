#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Rebuild avec les données privées
#   ./scripts/rebuild.sh <role> [switch|boot|test|build]
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

role=${1:?"Usage : rebuild.sh <role> [switch|boot|test|build]"}
action=${2:-switch}

flake=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )/.." && pwd )
sops=${SOPS_DIR:-$flake/sops}
fichier="$sops/prive-$role.yaml"
[ -e "$fichier" ] || { echo "STOP : $fichier introuvable" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. Déchiffre les données lues par Nix
if [ -r "$HOME/.config/sops/age/keys.txt" ]; then
  # Avec ta clé personnelle
  nix shell nixpkgs#sops -c \
    sops decrypt --output-type json "$fichier" > "$tmp/prive.json"
else
  # Avec la clé SSH de la machine
  sudo nix shell nixpkgs#sops nixpkgs#ssh-to-age -c sh -c '
    SOPS_AGE_KEY=$(ssh-to-age -private-key -i /etc/ssh/ssh_host_ed25519_key) \
      sops decrypt --output-type json "$1"' sh "$fichier" > "$tmp/prive.json"
fi

# 2. Ajoute les secrets, toujours chiffrés, pour sops-nix
cp "$sops"/*.yaml "$tmp/"

# 3. Rebuild, en remplaçant l'exemple de GitHub
sudo nixos-rebuild "$action" --flake "$flake#$role" --override-input prive "path:$tmp"
