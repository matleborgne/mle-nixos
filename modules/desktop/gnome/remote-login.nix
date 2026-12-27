{ config, lib, pkgs, pkgsUnstable, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# GNOME REMOTE LOGIN (RDP, Wayland, sans écran)
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Le client RDP arrive sur l'écran de connexion GDM, puis ouvre
# une session GNOME virtuelle. Aucune session n'a besoin d'être
# ouverte avant : ne PAS combiner avec gnome.autologin

# Une seule action manuelle, après le premier switch :
#   sudo grdctl --system rdp set-credentials
# Ces identifiants protègent l'accès à l'écran de connexion, ils sont
# distincts du compte Linux, et ne passent pas par le nix-store

{

  options.mle.desktop.gnome.remote-login = {

    enable = lib.mkOption {
      description = "GNOME remote login through RDP";
      type = lib.types.bool;
      default = false;
    };

    openFirewall = lib.mkOption {
      description = "Open RDP port 3389. If false, use a SSH tunnel";
      type = lib.types.bool;
      default = false;
    };

  };

  config = lib.mkIf config.mle.desktop.gnome.remote-login.enable (

  let
    home = config.users.users.gnome-remote-desktop.home;
    tls = "${home}/tls";

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    mle.desktop.gnome.base.enable = true;


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Module
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    assertions = [{
      assertion = !config.services.displayManager.autoLogin.enable;
      message = "mle.desktop.gnome.remote-login est incompatible avec l'autologin GDM";
    }];

    services.gnome.gnome-remote-desktop.enable = true;

    environment.systemPackages = with pkgsUnstable; [
      gnome-connections
    ];

    # NixOS installe l'unité mais ne la démarre pas au boot
    systemd.services.gnome-remote-desktop = {
      wantedBy = [ "graphical.target" ];
      wants = [ "gnome-remote-desktop-setup.service" ];
      after = [ "gnome-remote-desktop-setup.service" ];
    };

    # Configuration lue par le daemon système. Remplace "grdctl rdp enable",
    # qui cherche à activer l'unité systemd et échoue sur NixOS
    environment.etc."gnome-remote-desktop/grd.conf".text = ''
      [RDP]
      enabled=true
      port=3389
      tls-key=${tls}/tls.key
      tls-cert=${tls}/tls.crt
    '';

    # Certificat TLS auto-signé, généré au premier boot
    systemd.services.gnome-remote-desktop-setup = {
      description = "GNOME Remote Desktop : certificat TLS";
      path = [ pkgs.openssl ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "gnome-remote-desktop";
        UMask = "0077";
      };

      script = ''
        if [ ! -s ${tls}/tls.key ] || [ ! -s ${tls}/tls.crt ]; then
          mkdir -p ${tls}
          openssl req -x509 -newkey rsa:4096 -nodes -days 3650 \
            -subj "/CN=${config.networking.hostName}" \
            -keyout ${tls}/tls.key -out ${tls}/tls.crt
        fi
      '';
    };

    networking.firewall.allowedTCPPorts =
      lib.optional config.mle.desktop.gnome.remote-login.openFirewall 3389;

  });
}
