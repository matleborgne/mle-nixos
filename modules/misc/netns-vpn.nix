{ lib, config, pkgs, prive, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

# Espace réseau "vpn", dont la seule sortie vers internet est un tunnel WireGuard.
# Un service y entre avec :  serviceConfig.NetworkNamespacePath = "/run/netns/vpn"
#
# Valeurs, dans sops/prive-*.yaml :
#   netns-vpn:
#       adresse: "10.2.0.2/32"       # Addresse du fichier WireGuard
#       dns: "10.2.0.1"              # DNS
#       cle_publique: "..."          # PublicKey
#       serveur: "1.2.3.4:51820"     # Endpoint
#       lan: [ "192.168.1.0/24" ]    # facultatif, réseaux locaux joignables hors tunnel
#       hosts:                       # facultatif, noms ajoutés à /etc/hosts
#           "192.168.1.2": [ "nom.exemple.org" ]
#
# Clé privée, dans un fichier de secrets lu par sops-autoparse :
#   wireguard:
#       netns-vpn: "..."             # PrivateKey

{

  options.mle.misc.netns-vpn.enable = lib.mkOption {
    description = "Configure vpn network namespace";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.misc.netns-vpn.enable (

    let
      vpn = { adresse = ""; dns = ""; cle_publique = ""; serveur = ""; lan = [ ]; hosts = { }; }
        // (prive.netns-vpn or { });
      manquants = builtins.filter (nom: vpn.${nom} == "") [ "adresse" "dns" "cle_publique" "serveur" ];

      secret = "wireguard/netns-vpn";
      avecLan = vpn.lan != [ ];

      # Lien entre la machine et l'espace "vpn", pour le réseau local
      lienHote = "10.200.0.1";
      lienVpn = "10.200.0.2";

    in {

      # Sans ces valeurs, le rebuild s'arrête : rien ne doit tourner hors du tunnel
      assertions = [
        {
          assertion = manquants == [ ];
          message = "netns-vpn : valeurs manquantes dans prive-*.yaml : ${toString manquants}";
        }
        {
          # Sans fichier source, le secret n'est déclaré qu'ici, donc absent du YAML
          assertion = (builtins.tryEval "${config.sops.secrets.${secret}.sopsFile}").success;
          message = "netns-vpn : clé privée ${secret} absente des secrets sops";
        }
      ];


      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Espace réseau
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      systemd.services."netns@" = {
        description = "%I network namespace";
        before = [ "network.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart     = "${pkgs.iproute2}/bin/ip netns add %I";
          ExecStartPost = "${pkgs.iproute2}/bin/ip -n %I link set lo up";
          ExecStop      = "${pkgs.iproute2}/bin/ip netns del %I";
        };
      };


      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Tunnel : socket dans l'espace principal, interface dans "vpn"
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      networking.wireguard.interfaces.wgproton = {
        ips = [ vpn.adresse ];
        privateKeyFile     = "/run/secrets/${secret}";
        socketNamespace    = "init";
        interfaceNamespace = "vpn";
        mtu = 1280;
        peers = [{
          publicKey  = vpn.cle_publique;
          endpoint   = vpn.serveur;
          allowedIPs = [ "0.0.0.0/0" "::/0" ];
          persistentKeepalive = 25;
        }];
      };

      # Le chemin de la clé ne change jamais : sans ceci, une nouvelle clé
      # ne serait lue qu'au prochain démarrage
      sops.secrets.${secret}.restartUnits = [ "wireguard-wgproton.service" ];

      systemd.services.wireguard-wgproton = {
        bindsTo = [ "netns@vpn.service" ];
        after   = [ "netns@vpn.service" ];
      };


      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Réseau local, hors tunnel
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      networking.hosts = vpn.hosts;

      systemd.services.vpn-veth = lib.mkIf avecLan {
        description = "Lien réseau local pour le namespace vpn";
        after    = [ "netns@vpn.service" ];
        bindsTo  = [ "netns@vpn.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [ pkgs.iproute2 ];
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
        script = ''
          ip link del veth-host 2>/dev/null || true
          ip link add veth-host type veth peer name veth-vpn
          ip link set veth-vpn netns vpn
          ip addr add ${lienHote}/30 dev veth-host
          ip link set veth-host up
          ip -n vpn addr add ${lienVpn}/30 dev veth-vpn
          ip -n vpn link set veth-vpn up
          for dst in ${toString vpn.lan}; do
            ip -n vpn route add $dst via ${lienHote}
          done
        '';
        preStop = "ip link del veth-host || true";
      };

      boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkIf avecLan 1;

      networking.firewall = lib.mkIf avecLan {
        extraCommands = ''
          # Chaîne dédiée : ce que l'espace vpn a le droit de joindre hors tunnel
          iptables -N vpn-lan 2>/dev/null || iptables -F vpn-lan
          for dst in ${toString vpn.lan}; do
            iptables -A vpn-lan -d $dst -j ACCEPT
          done
          iptables -A vpn-lan -j DROP
          iptables -C FORWARD -i veth-host -j vpn-lan 2>/dev/null \
            || iptables -I FORWARD -i veth-host -j vpn-lan
          # Les réponses doivent pouvoir revenir
          iptables -C FORWARD -o veth-host -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null \
            || iptables -I FORWARD -o veth-host -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
          # NAT vers les réseaux locaux
          for dst in ${toString vpn.lan}; do
            iptables -t nat -C POSTROUTING -s ${lienVpn}/32 -d $dst -j MASQUERADE 2>/dev/null \
              || iptables -t nat -A POSTROUTING -s ${lienVpn}/32 -d $dst -j MASQUERADE
          done
        '';
        extraStopCommands = ''
          iptables -D FORWARD -i veth-host -j vpn-lan 2>/dev/null || true
          iptables -D FORWARD -o veth-host -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || true
          iptables -F vpn-lan 2>/dev/null || true
          iptables -X vpn-lan 2>/dev/null || true
          for dst in ${toString vpn.lan}; do
            iptables -t nat -D POSTROUTING -s ${lienVpn}/32 -d $dst -j MASQUERADE 2>/dev/null || true
          done
        '';
      };

  });
}
