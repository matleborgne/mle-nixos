{ lib, config, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

# Synchronise des fichiers chiffrés par sops, sans adresse écrite ici :
#   sops-push -from /dossier/local -to machine:/dossier/distant
#   sops-pull -from machine:/dossier/distant -to /dossier/local
# Seuls .sops.yaml et les *.yaml chiffrés sont copiés

{

  options.mle.apps.sops-sync.enable = lib.mkOption {
    description = "Configure sops-push and sops-pull";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.apps.sops-sync.enable (

  let
    rsync = "${pkgs.rsync}/bin/rsync";
    sops = "${pkgs.sops}/bin/sops";

    # Ne copie que ces fichiers : jamais une clé rangée là par erreur
    filtre = "--include='/.sops.yaml' --include='/*.yaml' --exclude='*'";

    # Lit -from et -to, commun aux deux commandes
    lireArguments = exemple: ''
      set -euo pipefail

      stop() { echo "STOP : $1" >&2; exit 1; }
      aide() { echo "Usage : ${exemple}"; }

      from=""
      to=""
      while [ $# -gt 0 ]; do
        case "$1" in
          -from|--from) [ $# -ge 2 ] || stop "-from sans valeur"; from=$2; shift 2 ;;
          -to|--to)     [ $# -ge 2 ] || stop "-to sans valeur";   to=$2;   shift 2 ;;
          -h|--help)    aide; exit 0 ;;
          *)            aide >&2; stop "argument inconnu : $1" ;;
        esac
      done

      # Retire les / de fin, pour toujours copier le contenu du dossier
      from=$(printf '%s' "$from" | sed 's:/*$::')
      to=$(printf '%s' "$to" | sed 's:/*$::')
      if [ -z "$from" ] || [ -z "$to" ]; then
        aide >&2
        stop "-from et -to sont obligatoires"
      fi

      # Refuse un dossier vide, un fichier en clair ou une clé privée
      verifier() {
        local f trouve=0
        for f in "$1"/*.yaml; do
          [ -e "$f" ] || continue
          trouve=1
          ${sops} filestatus "$f" 2>/dev/null | grep -q '"encrypted":true' \
            || stop "$f n'est pas chiffré"
        done
        [ "$trouve" = 1 ] || stop "aucun fichier .yaml dans $from"
        if [ -e "$1/.sops.yaml" ] && grep -q "AGE-SECRET-KEY" "$1/.sops.yaml"; then
          stop ".sops.yaml contient une clé privée"
        fi
      }
    '';

    sops-push = pkgs.writeShellScriptBin "sops-push" ''
      ${lireArguments "sops-push -from /dossier/local -to machine:/dossier/distant"}

      [ -d "$from" ] || stop "$from n'est pas un dossier local"
      verifier "$from"

      # L'ancienne version de chaque fichier est gardée dans anciens/
      ${rsync} -rtv ${filtre} \
        --backup --backup-dir="anciens/$(date +%F-%H%M%S)" "$from/" "$to/"
    '';

    sops-pull = pkgs.writeShellScriptBin "sops-pull" ''
      ${lireArguments "sops-pull -from machine:/dossier/distant -to /dossier/local"}

      case "$to" in
        /*) ;;
        *) stop "-to doit être un dossier local, avec son chemin complet" ;;
      esac

      anciens="$HOME/.local/state/sops-anciens/$(date +%F-%H%M%S)"
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT

      # 1. Télécharge à part, sans toucher aux fichiers en place
      ${rsync} -rt ${filtre} "$from/" "$tmp/"
      verifier "$tmp"

      # 2. Montre ce qui va changer
      change=0
      for f in "$tmp"/.sops.yaml "$tmp"/*.yaml; do
        [ -e "$f" ] || continue
        nom=$(basename "$f")
        if [ ! -e "$to/$nom" ]; then
          echo "nouveau  : $nom"
        elif cmp -s "$f" "$to/$nom"; then
          continue
        elif [ "$to/$nom" -nt "$f" ]; then
          echo "ATTENTION: $nom est plus récent ICI que dans $from"
        else
          echo "modifié  : $nom"
        fi
        change=1
        # Une clé inconnue ajoutée ici pourrait lire les prochains secrets
        if [ "$nom" = .sops.yaml ] && [ -e "$to/$nom" ]; then
          diff "$to/$nom" "$f" || true
        fi
      done

      if [ "$change" = 0 ]; then
        echo "Déjà à jour"
        exit 0
      fi

      read -rp "Remplacer les fichiers de $to ? (o/N) " rep
      [ "$rep" = o ] || { echo "Annulé"; exit 1; }

      # 3. Garde l'ancienne version, puis installe
      mkdir -p "$to" "$anciens"
      for f in "$to"/.sops.yaml "$to"/*.yaml; do
        [ ! -e "$f" ] || cp -p "$f" "$anciens/"
      done
      ${rsync} -rtc --chmod=F644 ${filtre} "$tmp/" "$to/"
      echo "Terminé. Ancienne version : $anciens"
    '';

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    environment.systemPackages = [ sops-push sops-pull ];

  });
}
