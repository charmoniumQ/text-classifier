# Sources:
# https://pyproject-nix.github.io/pyproject.nix/use-cases/pyproject.html
# https://pyproject-nix.github.io/uv2nix/usage/hello-world.html

{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs = {
        pyproject-nix.follows = "pyproject-nix";
        nixpkgs.follows = "nixpkgs";
      };
    };

    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs = {
        pyproject-nix.follows = "pyproject-nix";
        uv2nix.follows = "uv2nix";
        nixpkgs.follows = "nixpkgs";
      };
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
    };
  };

  outputs =
    inputs@{
      flake-parts,
      nixpkgs,
      uv2nix,
      pyproject-nix,
      pyproject-build-systems,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux" "x86_64-darwin" "aarch64-linux" "aarch64-darwin"
      ];
      perSystem =
        {
          self',
          pkgs,
          lib,
          ...
        }:
        let
          package-name = "text_classifier";
          impure-packages = [ pkgs.ruff pkgs.uv pkgs.just ];

          project = pyproject-nix.lib.project.loadPyproject { projectRoot = ./.; };
          workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };

          overlay = workspace.mkPyprojectOverlay {
            sourcePreference = "wheel";
          };

          pyprojectOverrides = final: prev: {
            # Implement build fixups here.
          };

          python = pkgs.python313;

          pythonSet =
            (pkgs.callPackage pyproject-nix.build.packages {
              inherit python;
            }).overrideScope
              (
                lib.composeManyExtensions [
                  pyproject-build-systems.overlays.default
                  overlay
                  pyprojectOverrides
                ]
              );

        in
        {
          packages = {
            default = self'.packages.${package-name};
            ${package-name} = python.pkgs.buildPythonPackage (
              (project.renderers.buildPythonPackage { inherit python; })
            );
            "${package-name}-env" = pythonSet.mkVirtualEnv "${package-name}-env" workspace.deps.default;
          };

          devShells = {
            pure = # original name is default
              let
                arg = project.renderers.withPackages {
                  inherit python;
                  extras = [
                    # Add groups found under optional-dependencies
                  ];
                };

                pythonEnv = python.withPackages arg;
              in
              pkgs.mkShell {
                packages = [ pythonEnv self'.packages.${package-name} ] ++ impure-packages;
                LD_LIBRARY_PATH = lib.optionalString pkgs.stdenv.isLinux "${pkgs.stdenv.cc.cc.lib}/lib";
                DYLD_LIBRARY_PATH = lib.optionalString pkgs.stdenv.isDarwin "${pkgs.stdenv.cc.cc.lib}/lib";
              };

            impure = pkgs.mkShell { # original name is impure
              packages = [ python ] ++ impure-packages;
              shellHook = ''
                unset PYTHONPATH
              '';
              LD_LIBRARY_PATH = "${pkgs.stdenv.cc.cc.lib}/lib";
            };

            uv2nix =
              let
                editableOverlay = workspace.mkEditablePyprojectOverlay {
                  root = "$REPO_ROOT";
                };
                editablePythonSet = pythonSet.overrideScope editableOverlay;
                virtualenv = editablePythonSet.mkVirtualEnv "${package-name}-dev-env" workspace.deps.default;
              in
              pkgs.mkShell {
                packages = [
                  virtualenv
                  pkgs.uv
                ];
                shellHook = ''
                  unset PYTHONPATH
                  export REPO_ROOT=$(git rev-parse --show-toplevel)
                '';
              };
          };
        };
    };
}
