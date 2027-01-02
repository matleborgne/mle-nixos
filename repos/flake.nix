{
  description = "Mes dépôts GitHub";

  inputs = {
    # Remplacés par ceux du flake principal (follows)
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    #av1-gtk4 = {
    #  url = "github:matleborgne/av1-gtk4";
    #  inputs.nixpkgs.follows = "nixpkgs-unstable";
    #};

    banquise = {
      url = "github:matleborgne/banquise";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Sans follows : ils gardent le nixpkgs de leur propre flake.lock
    chainladder.url = "github:matleborgne/chainladder-python";
    cockpit-podman.url = "github:matleborgne/cockpit-podman";
    fluent-gtk-theme.url = "github:matleborgne/Fluent-gtk-theme";
  };

  outputs = { self, ... }@inputs: {

    # Paquet par défaut de chaque dépôt : pkgs.mle.<nom>
    overlays.default = final: prev: {
      mle = builtins.mapAttrs
        (nom: depot: depot.packages.${final.stdenv.hostPlatform.system}.default)
        (removeAttrs inputs [ "self" "nixpkgs" "nixpkgs-unstable" ]);
    };

    nixosModules.default = {
      # Dépôts qui fournissent un module NixOS
      imports = [
        #inputs.av1-gtk4.nixosModules.default
        inputs.banquise.nixosModules.default
      ];
      nixpkgs.overlays = [ self.overlays.default ];
    };

  };
}
