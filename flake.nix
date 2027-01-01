{
  description = "mle-2026-09";

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Inputs - Every external data source
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixos-hardware.url = "github:NixOS/nixos-hardware";

    repos = {
      url = "path:./repos";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-unstable.follows = "nixpkgs-unstable";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    prive = {
      url = "path:./prive";
      flake = false;
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

  };

  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
  # Outputs - Variables
  # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

  outputs = {
    self,
    nixpkgs,
    nixpkgs-unstable,
    nixos-hardware,
    home-manager,
    ...
  } @inputs:

    let

      # ~~~~~~~~~~~~~~~~~~~~~~
      # System
      # ~~~~~~~~~~~~~~~~~~~~~~

      system = "x86_64-linux";
      hostPlatform = "x86_64-linux";
      lib = nixpkgs.lib;

      nixpkgsConfig = {
        allowUnfree = true;
      };

      pkgsUnstable = import nixpkgs-unstable {
        inherit system;
        config = nixpkgsConfig; 
      };

      # ~~~~~~~~~~~~~~~~~~~~~~
      # Private data
      # ~~~~~~~~~~~~~~~~~~~~~~
 
      sopsDir = "${inputs.prive}";
 
      # prive.json (machine) et prive-<nom>.json (inclus, ex : utilisateur)
      prives = map (f: builtins.fromJSON (builtins.readFile "${sopsDir}/${f}"))
        (builtins.filter (lib.hasSuffix ".json") (builtins.attrNames (builtins.readDir sopsDir)));
 
      # Clés libres : prive.json est lu en dernier, la machine a donc priorité
      # Clé "nixos" : fusion par NixOS, les listes s'additionnent
      prive = lib.foldl' lib.recursiveUpdate { } prives // {
        nixos = lib.mkMerge (map (p: p.nixos or { }) prives);
      };
      

      # ~~~~~~~~~~~~~~~~~~~~~~
      # Modules
      # ~~~~~~~~~~~~~~~~~~~~~~

      nixosModules = {
        default = { imports = lib.filter (p: lib.hasSuffix ".nix" (toString p)) (lib.filesystem.listFilesRecursive ./modules); };
        secrets = { imports = lib.filter (p: lib.hasSuffix ".nix" (toString p)) (lib.filesystem.listFilesRecursive ./secrets); };
      };

      baseModules = [
        nixosModules.default
        nixosModules.secrets
        home-manager.nixosModules.default
        inputs.sops-nix.nixosModules.sops
        inputs.repos.nixosModules.default
        ./base.nix

        {
          nixpkgs.config = nixpkgsConfig;
          nixpkgs.overlays = [ ];
        }
      ];

      isoModules = [
        ({ pkgs, modulesPath, ... }: {
          imports = [ (modulesPath + "/installer/cd-dvd/installation-cd-graphical-gnome.nix") ];
          environment.systemPackages = [ pkgs.neovim ];
        })
      ];


      # ~~~~~~~~~~~~~~~~~~~~~~
      # Roles
      # ~~~~~~~~~~~~~~~~~~~~~~

      roles = builtins.filter (x: x != null) (
                lib.mapAttrsToList(name: type: if type == "regular" && lib.hasSuffix ".nix" name
                then lib.removeSuffix ".nix" name else null) (
                  builtins.readDir ./roles
                )
              );

      roleSpecificModules = {
        lx600Iso = isoModules;
      };

      rolesConfigurations = builtins.listToAttrs (map (r: {
        name = r;
        value = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit inputs hostPlatform pkgsUnstable nixos-hardware self prive sopsDir;
          };
          modules = baseModules
            ++ [ ./roles/${r}.nix ]
            ++ (if builtins.hasAttr r roleSpecificModules then roleSpecificModules.${r} else []);
        };
      }) roles);


    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Configurations
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    in {
      nixosConfigurations = rolesConfigurations;
    };
}
