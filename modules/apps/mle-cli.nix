{ lib, config, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

# Commande unique pour lancer les scripts du dépôt :
#   mle <script> [arguments]  ->  scripts/<script>.sh [arguments]
# Un nouveau fichier dans scripts/ est disponible tout de suite, sans rebuild

{

  options.mle.apps.mle-cli = {

    enable = lib.mkOption {
      description = "Configure mle command, a prefix for every script";
      type = lib.types.bool;
      default = false;
    };

    path = lib.mkOption {
      description = "Dossier du dépôt, qui contient scripts/ et roles/";
      type = lib.types.str;
      default = "/etc/nixos/build";
    };

  };

  config = lib.mkIf config.mle.apps.mle-cli.enable (

  let
    cfg = config.mle.apps.mle-cli;

    mle = pkgs.writeShellScriptBin "mle" ''
      set -euo pipefail

      # MLE_DIR permet de viser un autre dossier, le temps d'une commande
      depot="''${MLE_DIR:-${cfg.path}}"

      # Nom et description (titre en tête du fichier) de chaque script
      liste() {
        local f
        for f in "$depot"/scripts/*.sh; do
          [ -e "$f" ] || continue
          printf '%s\t%s\n' "$(basename "$f" .sh)" \
            "$(head -n 10 "$f" | sed -n '/^# ~~~/{n;s/^# *//p;q}')"
        done
      }

      aide() {
        echo "Usage : mle <commande> [arguments]"
        echo
        echo "Commandes"
        liste | while IFS=$'\t' read -r nom description; do
          printf '  %-24s %s\n' "$nom" "$description"
        done
        echo
        echo "Scripts lus dans $depot/scripts"
      }

      case "''${1:-}" in
        ""|-h|--help|help)  aide; exit 0 ;;
        --liste)            liste; exit 0 ;;
        --roles)            cd "$depot/roles" && ls *.nix | sed 's/\.nix$//'; exit 0 ;;
        *[!a-zA-Z0-9_-]*)   echo "STOP : nom de commande invalide : $1" >&2; exit 1 ;;
      esac

      commande=$1
      shift
      script="$depot/scripts/$commande.sh"
      if [ ! -e "$script" ]; then
        echo "STOP : la commande \"$commande\" n'existe pas" >&2
        echo "Lance mle sans argument pour voir la liste" >&2
        exit 1
      fi

      export MLE_CMD="mle $commande"
      exec ${pkgs.bash}/bin/bash "$script" "$@"
    '';

    # Touche tabulation dans fish : commandes, puis rôles et actions
    completion = pkgs.writeTextDir "share/fish/vendor_completions.d/mle.fish" ''
      function __mle_position
        test (count (commandline -opc)) -eq $argv[1]
      end
      function __mle_commande
        set -l mots (commandline -opc)
        test (count $mots) -ge 2; and contains -- "$mots[2]" $argv
      end

      complete -c mle -f
      complete -c mle -n "__mle_position 1" -a "(mle --liste)"
      complete -c mle -n "__mle_commande rebuild diff repl eval; and __mle_position 2" -a "(mle --roles)"
      complete -c mle -n "__mle_commande check" -a "(mle --roles)"
      complete -c mle -n "__mle_commande rebuild; and __mle_position 3" \
        -a "switch boot test build dry-activate install"
      complete -c mle -n "not __mle_position 1; and not __mle_commande rebuild diff repl eval check status secrets cleanup store" -F
      complete -c mle -n "__mle_commande store; and __mle_position 2" -a "(mle store --noms)"
      complete -c mle -n "__mle_commande secrets; and __mle_position 2" \
        -a "list edit keys push pull"
      complete -c mle -n "__mle_commande secrets; and __mle_position 3; and contains -- (commandline -opc)[3] edit keys" \
        -a "(mle secrets --fichiers)"
    '';

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    environment.systemPackages = [ mle completion ];

  });
}
