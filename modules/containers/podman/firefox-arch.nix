{ lib, config, pkgs, prive, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# CONTAINERS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

{

  options.mle.containers.podman.firefox-arch = {

    enable = lib.mkOption {
      description = "Configure podman firefox container";
      type = lib.types.bool;
      default = false;
    };

    vpn = lib.mkOption {
      description = "Enferme firefox dans l'espace réseau de mle.misc.netns-vpn";
      type = lib.types.bool;
      default = false;
    };

  };

  config = lib.mkIf config.mle.containers.podman.firefox-arch.enable (

    let
      cname = "firefox-arch";
      vpn = config.mle.containers.podman.firefox-arch.vpn;

      containerfile = pkgs.writeText "Containerfile" ''
        FROM archlinux
        RUN pacman -Syu --noconfirm firefox xkeyboard-config libpulse
        RUN pacman -Scc --noconfirm && rm -rf /var/cache/pacman/pkg/*
      '';

      # Refuse de lancer Firefox hors de l'espace réseau vpn
      garde = pkgs.writeText "ff-guard.sh" ''
        #!/bin/sh
        ifaces=$(tail -n +3 /proc/net/dev | cut -d: -f1 | tr -d ' ')
        for i in $ifaces; do
          case "$i" in
            lo|wgproton|veth-vpn) ;;
            *) echo "ERREUR : interface '$i' visible, hors namespace VPN. Refus de démarrer." >&2; exit 1 ;;
          esac
        done
        echo "$ifaces" | grep -qx wgproton || { echo "ERREUR : tunnel wgproton absent. Refus de démarrer." >&2; exit 1; }
        exec /usr/bin/firefox --name ${cname} "$@"
      '';

      resolv = pkgs.writeText "resolv-vpn.conf" "nameserver ${prive.netns-vpn.dns or ""}\n";

      allUsers = builtins.attrNames config.users.users;
      normalUsers = builtins.filter (user: config.users.users.${user}.isNormalUser) allUsers;
      user = (if builtins.length normalUsers > 0 then builtins.elemAt normalUsers 0 else "root");
      uid = toString config.users.users.${user}.uid;

    in {

      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Host prerequisites
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      mle.misc.podman.enable = true;
      mle.misc.netns-vpn.enable = lib.mkIf vpn true;
      

      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Container build
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      systemd.services."build-${cname}" = {
        description = "Build ${cname} podman image";
        path = [ pkgs.podman ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = lib.mkForce user;     
        };
        script = ''
          podman build -t localhost/${cname} -f ${containerfile} \
            --build-arg UID=${uid} --build-arg GID=${uid} --build-arg UNAME=${user}
        '';
        wantedBy = [ "multi-user.target" ];
      };

      
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Quadlet build
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      virtualisation.oci-containers = {
        backend = "podman";
        containers.${cname} = {
          image = "localhost/${cname}";
          autoStart = false;
          user = "${uid}:${uid}";

          environment = {
            PULSE_SERVER       = "unix:/run/user/${uid}/pulse/native";
            XDG_DATA_DIRS      = "/usr/share";
            MOZ_ENABLE_WAYLAND = "1";
            WAYLAND_DISPLAY    = "wayland-0";
            XDG_RUNTIME_DIR    = "/run/user/${uid}";
            HOME               = "/home/${user}";
          };

          volumes = [
            "/run/user/${uid}/wayland-0:/run/user/${uid}/wayland-0:U"
            "/run/user/${uid}/pulse:/run/user/${uid}/pulse:U"
            "/run/user/${uid}/dconf:/run/user/${uid}/dconf:U"
          ] ++ lib.optionals vpn [
            "${resolv}:/etc/resolv.conf:ro"
            "${garde}:/usr/local/bin/ff-guard:ro"
          ] ++ (prive.podman.${cname}.volumes or [ ]);   # dossiers privés, dans sops/prive-*.yaml

          extraOptions = [
            "--interactive" "--tty" "--read-only" "--userns=keep-id"
            "--cap-drop=CAP_AUDIT_WRITE" "--cap-drop=CAP_MKNOD" "--cap-drop=CAP_NET_RAW"
            "--security-opt=no-new-privileges"
          ] ++ lib.optional vpn "--network=host";   # "host" = le réseau du service, donc l'espace vpn

          entrypoint = if vpn then "/bin/sh" else "/usr/bin/firefox";
          cmd = if vpn then [ "/usr/local/bin/ff-guard" ] else [ "--name" "${cname}" ];

        };
      };

      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Fine tuning
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

        systemd.services."podman-${cname}" = {
          serviceConfig.User = lib.mkForce user;
          serviceConfig.Restart = lib.mkForce "no";

          # Sans tunnel, le service ne démarre pas. S'il tombe, Firefox s'arrête
          serviceConfig.NetworkNamespacePath = lib.mkIf vpn "/run/netns/vpn";
          bindsTo = lib.optional vpn "wireguard-wgproton.service";
          after = lib.optionals vpn [ "wireguard-wgproton.service" "vpn-veth.service" ];
        };

  });
}
