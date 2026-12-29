{ config, lib, pkgs, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# FLATPAKS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Flatpaks are flatpak apps declarative configuration
# Pay attention that flatpak has risk to be inpure
# As it could not be avoided users imperative commands
# directly in the terminal
# So avoid using flatpaks in strict pure evaluations

{

  options.mle.flatpaks.kdenlive.enable = lib.mkOption {
    description = "Enable KDENLIVE flatpak";
    type = lib.types.bool;
    default = false;
  };
  
  config = lib.mkIf config.mle.flatpaks.kdenlive.enable (

  {


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    mle.misc.flatpak.enable = lib.mkForce true;


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Flatpak configuration
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    systemd.user.services.flatpak-kdenlive = {
      wantedBy = [ "default.target" ];
      path = [ pkgs.bash pkgs.flatpak ];
      script = ''
        flatpak install --or-update --system --noninteractive flathub org.kde.kdenlive

        # Taille du texte, appliquée aussi depuis l'icône fournie par le flatpak
        flatpak override --user --env=QT_FONT_DPI=105 org.kde.kdenlive

        cat << EOF | flatpak run --command=/bin/bash org.kde.kdenlive
          # TODO : command line for installing SAM2 object detection
          # and other AI tools
        EOF
      '';
    };


  });
}
