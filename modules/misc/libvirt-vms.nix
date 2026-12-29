{ config, lib, pkgs, prive, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# MISC
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Misc are configuration very specific which does not enter
# in apps, bundles, desktop or hardware categories

# Déclare dans libvirt chaque machine virtuelle de sops/prive-*.yaml :
#   vms:
#       101-exemple:                       # nom de la VM
#           vcpu: 4
#           ram: 8                         # en Gio
#           mac: "52:54:00:00:00:01"       # fixe, sinon elle changerait à chaque fois
#           disque: 101-exemple            # facultatif, fichier de /var/machines, par défaut le nom
#           os: "almalinux.org/almalinux/10"   # facultatif, icône dans virt-manager
#           looking_glass: true            # facultatif, mémoire partagée de 128 Mo
#           partages:                      # facultatif, nom vu dans la VM: dossier de l'hôte
#               documents: /srv/documents
#           pci: [ "15:00.0", "15:00.1" ]  # facultatif, cartes de l'hôte confiées à la VM (voir lspci)
#           peripheriques: |               # facultatif, XML ajouté tel quel dans <devices>
#               <tpm model='tpm-crb'><backend type='emulator' version='2.0'/></tpm>

{

  options.mle.misc.libvirt-vms.enable = lib.mkOption {
    description = "Define libvirt virtual machines from private data";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.misc.libvirt-vms.enable (

    let
      vms = prive.vms or { };

      # Une valeur oubliée ou mal orthographiée arrête le rebuild
      obligatoires = [ "vcpu" "ram" "mac" ];
      facultatifs = [ "disque" "os" "looking_glass" "partages" "pci" "peripheriques" ];
      erreurs = lib.concatLists (lib.mapAttrsToList (nom: vm:
        map (c: "${nom} : ${c} manque") (lib.subtractLists (builtins.attrNames vm) obligatoires)
        ++ map (c: "${nom} : ${c} inconnu") (lib.subtractLists (obligatoires ++ facultatifs) (builtins.attrNames vm))
        ++ map (c: "${nom} : adresse pci invalide : ${toString c}") (builtins.filter (c: lirePci c == null) (vm.pci or [ ]))
      ) vms);

      # "15:00.1" -> [ "15" "00" "1" ], comme affiché par lspci
      lirePci = adresse: builtins.match "([0-9a-f]{2}):([0-9a-f]{2})\\.([0-7])" (toString adresse);

      # Chaque carte a sa place fixe dans la VM, à partir du bus 0x0c
      cartePci = i: adresse:
        let hote = lirePci adresse;
        in ''
          <hostdev mode="subsystem" type="pci" managed="yes">
            <source>
              <address domain="0x0000" bus="0x${builtins.elemAt hote 0}" slot="0x${builtins.elemAt hote 1}" function="0x${builtins.elemAt hote 2}"/>
            </source>
            <address type="pci" domain="0x0000" bus="0x${lib.toLower (lib.fixedWidthString 2 "0" (lib.toHexString (12 + i)))}" slot="0x00" function="0x0"/>
          </hostdev>
        '';

      e = valeur: lib.escapeXML (toString valeur);

      modele = nom: vm: pkgs.writeText "libvirt-guest-${nom}.xml" ''
        <domain type="kvm">

          <name>${e nom}</name>
          <uuid>UUID</uuid>
          ${lib.optionalString (vm ? os) ''
            <metadata>
              <libosinfo:libosinfo xmlns:libosinfo="http://libosinfo.org/xmlns/libvirt/domain/1.0">
                <libosinfo:os id="http://${e vm.os}"/>
              </libosinfo:libosinfo>
            </metadata>
          ''}

          <os firmware='efi'>
            <type arch='x86_64' machine='pc-q35-10.1'>hvm</type>
            <firmware>
              <feature enabled='no' name='enrolled-keys'/>
              <feature enabled='yes' name='secure-boot'/>
            </firmware>
            <loader readonly='yes' secure='yes' type='pflash' format='raw'>${pkgs.qemu_kvm}/share/qemu/edk2-x86_64-secure-code.fd</loader>
            <nvram template='${pkgs.qemu_kvm}/share/qemu/edk2-i386-vars.fd' templateFormat='raw' format='raw'>/var/lib/libvirt/qemu/nvram/${e nom}_VARS.fd</nvram>
            <boot dev='hd'/>
          </os>

          <memory unit='GiB'>${e vm.ram}</memory>
          <currentMemory unit="GiB">${e vm.ram}</currentMemory>
          <memoryBacking>
            <source type="memfd"/>
            <access mode="shared"/>
          </memoryBacking>
          <vcpu placement="static">${e vm.vcpu}</vcpu>
          <cpu mode='host-passthrough' check='none' migratable='on'/>
          <features>
            <acpi/>
          </features>

          <devices>

            <!-- GENERAL CONFIGURATION -->
            <interface type='network'>
              <mac address='${e vm.mac}'/>
              <source network='default'/>
              <model type='virtio'/>
            </interface>

            <sound model="ich9">
              <address type="pci" domain="0x0000" bus="0x00" slot="0x1b" function="0x0"/>
            </sound>

            <redirdev bus="usb" type="spicevmc">
              <address type="usb" bus="0" port="2"/>
            </redirdev>

            <redirdev bus="usb" type="spicevmc">
              <address type="usb" bus="0" port="3"/>
            </redirdev>

            <rng model="virtio">
              <backend model="random">/dev/urandom</backend>
              <address type="pci" domain="0x0000" bus="0x07" slot="0x00" function="0x0"/>
            </rng>

            <!-- DISK AND FILESYSTEMS -->
            <disk type="file" device="disk">
              <driver name="qemu" type="qcow2"/>
              <source file="/var/machines/${e (vm.disque or nom)}"/>
              <target dev="vda" bus="virtio"/>
            </disk>

            ${lib.concatStrings (lib.mapAttrsToList (cible: dossier: ''
              <filesystem type='mount' accessmode='passthrough'>
                <driver type='virtiofs'/>
                <source dir='${e dossier}'/>
                <target dir='${e cible}'/>
              </filesystem>
            '') (vm.partages or { }))}

            <!-- VIDEO CONFIG FOR SPICE GUEST -->
            <graphics type='spice'>
              <listen type='none'/>
              <gl enable='yes' rendernode='/dev/dri/renderD128'/>
            </graphics>

            <video>
              <model type='virtio' heads='1' primary='yes'>
                <acceleration accel3d='yes'/>
              </model>
            </video>

            <channel type="spicevmc">
              <target type="virtio" name="com.redhat.spice.0"/>
              <address type="virtio-serial" controller="0" bus="0" port="1"/>
            </channel>

            <!-- PCI PASSTHROUGH -->
            ${lib.concatStrings (lib.imap0 cartePci (vm.pci or [ ]))}

            ${lib.optionalString (vm.looking_glass or false) ''
              <!-- LOOKING GLASS SHARED MEMORY -->
              <shmem name='looking-glass'>
                <model type='ivshmem-plain'/>
                <size unit='M'>128</size>
              </shmem>
            ''}

            ${vm.peripheriques or ""}

          </devices>
        </domain>
      '';

    in {

      assertions = [{
        assertion = erreurs == [ ];
        message = "libvirt-vms, dans prive-*.yaml :\n  ${lib.concatStringsSep "\n  " erreurs}";
      }];


      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Recursive activation of other mle.<modules>
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      mle.misc.libvirt.enable = true;


      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      # Un service par VM, qui la crée ou la met à jour sans la démarrer
      # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

      systemd.services = lib.mapAttrs' (nom: vm: lib.nameValuePair "libvirt-guest-${nom}" {
        after = [ "libvirtd.service" ];
        requires = [ "libvirtd.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [ pkgs.libvirt ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = "yes";
        };

        # Reprend l'identifiant de la VM si elle existe déjà. Sinon libvirt en crée un
        script = ''
          uuid="$(virsh domuuid ${lib.escapeShellArg nom} 2>/dev/null || true)"
          virsh define <(sed "s/UUID/$uuid/" ${modele nom vm})
        '';
      }) vms;

  });
}
