{ lib, config, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

{

  options.mle.apps.sops-autoparse.enable = lib.mkOption {
    description = "Configure sops-autoparse app";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.apps.sops-autoparse.enable (
  
  let
    # Fichier sops -> liste des chemins, ex : [ "ssh/privkey" "ssh/config" ]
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
            throw "sops-auto : nom non géré dans ${toString fichier} : ${debut}"
 
          # Pas de valeur : c'est un niveau, comme "ssh:"
          else if valeur == "" || lib.hasPrefix "#" valeur then
            etat // { parents = parents ++ [ { inherit retrait nom; } ]; }
 
          # Entrée vide, rien à déposer
          else if valeur == "null" || valeur == "{}" || valeur == "[]" then etat
 
          # sops-nix n'accepte que du texte
          else if lib.hasPrefix "ENC[" valeur && !(contient ",type:str]" ligne) then
            throw "sops-auto : ${chemin} n'est pas du texte, ajoute des guillemets dans ${toString fichier}"
 
          else etat // { secrets = etat.secrets ++ [ chemin ]; };
    in
      (builtins.foldl' lireLigne { parents = [ ]; secrets = [ ]; }
        (lib.splitString "\n" donnees)).secrets;
  
  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    
  });
}
