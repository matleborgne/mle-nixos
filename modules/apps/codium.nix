{ lib, config, pkgs, pkgsUnstable, ... }:

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# APPS
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# Apps modules are the place for customization of individual apps
# This is not the place for bundles, hardware, desktop, etc.
# Only for individual applications

{

  options.mle.apps.codium.enable = lib.mkOption {
    description = "Configure CODIUM app";
    type = lib.types.bool;
    default = false;
  };

  config = lib.mkIf config.mle.apps.codium.enable (
  
  let
    allUsers = builtins.attrNames config.users.users;
    normalUsers = builtins.filter (user: config.users.users.${user}.isNormalUser) allUsers;
    user = (if builtins.length normalUsers > 0 then builtins.elemAt normalUsers 0 else "root");

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # TODO : remove this when imageio bug is solved

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    pythonEnv = pkgsUnstable.python3.withPackages (ps: with ps; [
      jupyter ipykernel pipdeptree
      pandas numpy openpyxl xlrd
      matplotlib seaborn plotly
      pyarrow polars fastparquet
      scikit-learn statsmodels
      jellyfish chardet levenshtein
      sparse dill patsy
      #ydata-profiling
      flashtext
      pypdf
      # pymupdf
      pyyaml
      # chainladder
      # hdbscan            # cf. note plus bas
      # scikit-learn-extra # cf. note plus bas
    ]);

    vscodeWithExtensions = pkgsUnstable.vscode-with-extensions.override {
      vscode = pkgsUnstable.vscodium;
      vscodeExtensions = with pkgsUnstable.vscode-extensions; [
        ms-ceintl.vscode-language-pack-fr
        pkief.material-icon-theme
        gruntfuggly.todo-tree
        ms-python.python
        ms-python.vscode-pylance
        ms-toolsai.jupyter
        ms-toolsai.jupyter-renderers
        oderwat.indent-rainbow
        christian-kohler.path-intellisense
        jnoortheen.nix-ide
        brettm12345.nixfmt-vscode
        arrterian.nix-env-selector
        timonwong.shellcheck
        github.github-vscode-theme
      ];
    };

    settingsJson = pkgs.writeText "vscodium-settings.json" (builtins.toJSON {
      "workbench.colorTheme" = "Visual Studio Light";
      "workbench.statusBar.visible" = false;
      "workbench.editor.enablePreview" = false;
      "workbench.startupEditor" = "none";
      "editor.minimap.enabled" = false;
      "window.zoomLevel" = 0.8;
      "python.defaultInterpreterPath" = "${pythonEnv}/bin/python3";
    });

    localeJson = pkgs.writeText "vscodium-locale.json" (builtins.toJSON {
      locale = "fr";
    });

  in {

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Recursive activation of other mle.<modules>
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~



    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # Activation and customization of APP
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    # TODO : retirer quand le backport #580682 sera dans le channel
    nixpkgs.overlays = [
      (final: prev: {
        pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
          (pyFinal: pyPrev: {
            imageio = pyPrev.imageio.overridePythonAttrs (old: {
              disabledTests = (old.disabledTests or [ ]) ++ [
                "test_png_16bit"
                "test_png"
              ];
            });
          })
        ];
      })
    ];
    # ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

    environment.systemPackages = [
      vscodeWithExtensions
      pythonEnv
    ];

    system.activationScripts.vscodiumSettings = lib.mkIf (user != null) ''
      dir="/home/${user}/.config/VSCodium/User"
      mkdir -p "$dir"
      install -o "${user}" -g users -m 0644 ${settingsJson} "$dir/settings.json"
      install -o "${user}" -g users -m 0644 ${localeJson} "$dir/locale.json"

      ${pkgs.util-linux}/bin/runuser -u "${user}" -- \
        ${pythonEnv}/bin/python -m ipykernel install \
        --user --name=nixos-pandas --display-name "NixOS (pandas)" \
        > /home/${user}/.cache/ipykernel-install.log 2>&1 || true
    '';

    systemd.services.shortcut-codium = {
      wantedBy = [ "multi-user.target" ];
      script = ''
        echo "[Desktop Entry]
        Type=Application
        Name=VSCodium
        Exec=codium
        Icon=visual-studio-code" > /home/"${user}"/.local/share/applications/codium.desktop
      '';
    };

  });
}
