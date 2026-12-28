{ lib, config, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

{

  options.mle.apps.sops-autoparse = {

    enable = lib.mkOption {
      description = "Configure sops-autoparse app";
      type = lib.types.bool;
      default = false;
    };

    files = lib.mkOption {
      description = "Fichiers sops dont chaque valeur devient un secret";
      default = { };
      type = lib.types.attrsOf (lib.types.submodule {
        options = {

          file = lib.mkOption {
            description = "Fichier YAML chiffré par sops";
            type = lib.types.path;
          };

          owner = lib.mkOption {
            description = "Propriétaire par défaut des secrets du fichier";
            type = lib.types.str;
            default = "root";
          };

        };
      });
    };

  };

  config = lib.mkIf config.mle.apps.sops-autoparse.enable (

  let
    cfg = config.mle.apps.sops-autoparse;

    # Un fichier absent est ignoré, pour pouvoir évaluer le dépôt public seul
    presents = lib.filterAttrs (_: f: builtins.pathExists f.file) cfg.files;
    absents = lib.filterAttrs (_: f: !builtins.pathExists f.file) cfg.files;

    # Fichier sops -> liste des chemins, ex : [ "ssh/privkey" "ssh/config" ]
    # sops laisse les noms en clair : rien n'est déchiffré pendant le rebuild
    listeSecrets = fichier:
      let
        # Les métadonnées de sops sont toujours à la fin, sous "sops:"
        donnees = builtins.head
          (lib.splitString "\nsops:\n" (builtins.readFile fichier));

        contient = motif: texte:
          builtins.replaceStrings [ motif ] [ "" ] texte != texte;

        lireLigne = etat: ligne:
          let
            # Seul le début compte : les valeurs chiffrées peuvent être très longues
            debut = builtins.substring 0 200 ligne;
            champs = builtins.match "( *)([A-Za-z0-9_.-]+):(.*)" debut;
            retrait = builtins.stringLength (builtins.elemAt champs 0);
            nom = builtins.elemAt champs 1;
            valeur = lib.trim (builtins.elemAt champs 2);

            # Niveaux qui contiennent encore cette ligne
            parents = builtins.filter (p: p.retrait < retrait) etat.parents;
            chemin = lib.concatStringsSep "/" (map (p: p.nom) parents ++ [ nom ]);
          in
            # Ligne vide, commentaire ou élément de liste
            if builtins.match " *(#.*|-.*|---)?" debut != null then etat

            else if champs == null then
              throw "sops-autoparse : nom non géré dans ${toString fichier} : ${debut}"

            # Pas de valeur : c'est un niveau, comme "ssh:"
            else if valeur == "" || lib.hasPrefix "#" valeur then
              etat // { parents = parents ++ [ { inherit retrait nom; } ]; }

            # Entrée vide, rien à déposer
            else if valeur == "null" || valeur == "{}" || valeur == "[]" then etat

            # sops-nix n'accepte que du texte
            else if lib.hasPrefix "ENC[" valeur && !(contient ",type:str]" ligne) then
              throw "sops-autoparse : ${chemin} n'est pas du texte, ajoute des guillemets dans ${toString fichier}"

            else etat // { secrets = etat.secrets ++ [ chemin ]; };
      in
        (builtins.foldl' lireLigne { parents = [ ]; secrets = [ ]; }
          (lib.splitString "\n" donnees)).secrets;

    # Un secret sops-nix par nom trouvé
    # mkDefault : chaque secret reste modifiable un par un dans un rôle
    declarer = f: nom: { sopsFile = f.file; } // (
      # Inclus par base.nix pour tous les utilisateurs : ssh exige alors
      # un fichier appartenant à root, et lisible par tous
      if nom == "ssh/config" then {
        owner = lib.mkDefault "root";
        mode = lib.mkDefault "0444";
      } else {
        owner = lib.mkDefault f.owner;
      }
    );

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    sops.secrets = lib.mkMerge (lib.mapAttrsToList (_: f:
      lib.genAttrs (listeSecrets f.file) (declarer f)
    ) presents);

    warnings = lib.mapAttrsToList (nom: f:
      "sops-autoparse : ${toString f.file} introuvable, secrets de ${nom} ignorés"
    ) absents;

  });
}
