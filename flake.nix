{
  description = "Air-gapped LazyVim bundle";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # AppImage bundler - packages the Nix closure as a standalone AppImage
    # Pinned to 7946add: later revisions fail to start on hosts without
    # /nix/store (https://github.com/ralismark/nix-appimage/pull/31).
    # Remove the pin once that fix is merged.
    nix-appimage = {
      url = "github:ralismark/nix-appimage/7946addbc0d97e358a6d7aefe5e82310f0fe6b18";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixvim, nix-appimage }:
    let
      systems = [ "x86_64-linux" ];
      forEachSystem = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forEachSystem (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};

          # Build the neovim package using nixvim.
          # nixvim installs all plugins into the Nix store and generates a
          # wrapper that points lazy.nvim to those pre-fetched paths - no
          # network access required at runtime.
          nvimPkg = nixvim.legacyPackages.${system}.makeNixvimWithModule {
            module = ./neovim-module.nix;
          };
        in
        {
          default = nvimPkg;
          nvim = nvimPkg;

          # nix build .#appimage  ->  produces nvim.AppImage
          # Bundles the entire Nix closure (neovim + all plugins + runtimes)
          # into a single self-contained AppImage.
          appimage = nix-appimage.bundlers.${system}.default nvimPkg;
        });

      # nix flake check
      checks = forEachSystem (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib;
          nvim = self.packages.${system}.default;
          bundled = nvim.config.extraPackages ++ nvim.config.extraPackagesAfter
            ++ map (p: p.plugin or p) nvim.config.plugins.lazy.plugins;
          names = lib.unique (map
            (p: lib.removeSuffix "-with-X" (lib.removeSuffix "-wrapper" (lib.removeSuffix "-wrapped" (lib.getName p))))
            bundled);
        in
        {
          behaviour = pkgs.runCommand "behaviour-tests" { } ''
            bash ${./tests}/run.sh ${nvim}/bin/nvim
            touch $out
          '';

          # everything that ships has a row (and so a license) in the README
          inventory = pkgs.runCommand "readme-inventory" { } ''
            missing=
            for n in ${lib.escapeShellArgs names}; do
              grep -qiE "^\| $n( |\|)" ${./README.md} || missing="$missing $n"
            done
            [ -z "$missing" ] || { echo "not listed in README.md:$missing"; exit 1; }
            touch $out
          '';

          # cron ORs day-of-month and day-of-week if both are restricted
          workflows = pkgs.runCommand "workflow-cron" { } ''
            if grep -rnE "cron: *['\"][^ ]+ +[^ ]+ +[^* ]+ +[^ ]+ +[^*'\" ]+['\"]" ${./.github/workflows}; then
              echo "cron restricts day-of-month and day-of-week: they are ORed"; exit 1
            fi
            touch $out
          '';
        });

      # Use as an overlay in NixOS / home-manager
      overlays.default = _final: _prev: {
        nvim-airgap = self.packages.${_prev.system}.default;
      };

      # home-manager module: adds the nvim package and wires XDG config
      homeManagerModules.default = import ./hm-module.nix self;
    };
}
