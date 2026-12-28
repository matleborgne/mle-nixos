{ config, lib, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

# Autorise des utilisateurs à piloter certains services système
# sans mot de passe. Les noms se donnent dans un .nix privé :
#   mle.misc.polkit-units.users.<utilisateur> = [ "exemple.service" ];

{

  options.mle.misc.polkit-units = {

    enable = lib.mkOption {
      description = "Allow users to manage some system units without password";
      type = lib.types.bool;
      default = false;
    };

    users = lib.mkOption {
      description = "Unités autorisées pour chaque utilisateur, avec leur suffixe";
      type = lib.types.attrsOf (lib.types.listOf (lib.types.strMatching ".+\\.[a-z]+"));
      default = { };
      example = { alice = [ "exemple.service" ]; };
    };

    verbs = lib.mkOption {
      description = "Actions systemctl autorisées";
      type = lib.types.listOf lib.types.str;
      default = [ "start" "stop" "restart" ];
    };

  };

  config = lib.mkIf config.mle.misc.polkit-units.enable (

  let
    cfg = config.mle.misc.polkit-units;

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Module
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    security.polkit.enable = true;

    # toJSON écrit les listes Nix directement en JavaScript
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        var users = ${builtins.toJSON cfg.users};
        var verbs = ${builtins.toJSON cfg.verbs};

        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            users.hasOwnProperty(subject.user) &&
            users[subject.user].indexOf(action.lookup("unit")) >= 0 &&
            verbs.indexOf(action.lookup("verb")) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';

  });
}
