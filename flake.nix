{
  description = "Pinned tools for the Home Assistant blueprints and the ha Nushell module";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      # Calls `f` with each system's packages, the repo's tools, and their
      # environment.
      forSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          let
            pkgs = nixpkgs.legacyPackages.${system};
            python = pkgs.python314;
          in
          f {
            inherit pkgs;
            tools = [
              pkgs.nushell
              pkgs.uv
              python
              # Formatters, for scripts/format.nu.
              pkgs.nixfmt
              pkgs.prettier
              pkgs.ruff
            ];
            # Run test scripts on the pinned Python instead of letting uv download one.
            env = {
              UV_PYTHON = "${python}/bin/python3";
              UV_PYTHON_DOWNLOADS = "never";
            };
          }
        );
    in
    {
      devShells = forSystems (
        {
          pkgs,
          tools,
          env,
        }:
        {
          default = pkgs.mkShellNoCC {
            packages = tools;
            inherit env;
          };
        }
      );

      # `nix run .#<name> -- <args>` runs a repo script with the pinned tools,
      # whatever Nushell is installed. It runs the working tree's copy, so
      # uncommitted changes count.
      apps = forSystems (
        {
          pkgs,
          tools,
          env,
        }:
        let
          app = name: script: description: {
            type = "app";
            program = pkgs.lib.getExe (
              pkgs.writeShellApplication {
                inherit name;
                runtimeInputs = tools;
                runtimeEnv = env;
                text = ''exec nu "$(git rev-parse --show-toplevel)/${script}" "$@"'';
              }
            );
            meta = { inherit description; };
          };
        in
        {
          format = app "format" "scripts/format.nu" "Format the repo's files";
          check = app "check" "scripts/check.nu" "Check Nushell files parse and run the tests";
          upload = app "upload" "blueprints/upload.nu" "Upload the blueprints to Home Assistant";
        }
      );
    };
}
