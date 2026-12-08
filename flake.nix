{
  description = "zoekt-mcp: M365-Authenticated Sourcegraph Zoekt MCP Server";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/2786a2a72088ecf32aea5b3ec52099e6a7cff78f";
    shac-src = {
      url = "github:shac-project/shac/7cd3f482a04f0fa6c4432f00ca495b2cc4fb288e";
      flake = false;
    };
    shac-mcp-src = {
      url = "github:InnodataAgenticResearch/shac-mcp/9cc43fd2132b7a3e4320532300525c3107d32fde";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      shac-src,
      shac-mcp-src,
    }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      shacFor = pkgs: pkgs.callPackage ./nix/shac.nix { src = shac-src; };

      shacMcpFor =
        pkgs:
        pkgs.callPackage "${shac-mcp-src}/nix/shac-mcp.nix" {
          shac = shacFor pkgs;
          toolPackages = [ pkgs.git ];
        };

      zoektMcpFor =
        pkgs:
        pkgs.python3Packages.buildPythonApplication {
          pname = "zoekt-mcp";
          version = "0.4.2";
          pyproject = true;
          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./pyproject.toml
              ./README.md
              ./LICENSE
              ./src
            ];
          };
          build-system = [ pkgs.python3Packages.hatchling ];
          dependencies = with pkgs.python3Packages; [
            mcp
            httpx
            pydantic
          ];
          doCheck = false;
          meta = {
            description = "M365-Authenticated Sourcegraph Zoekt Code Search MCP Server";
            mainProgram = "zoekt-mcp";
          };
        };

      pythonFor =
        pkgs:
        pkgs.python3.withPackages (
          ps: with ps; [
            hypothesis
            mcp
            httpx
            pydantic
            respx
            pytest
            pytest-asyncio
            pytest-cov
            pytest-randomly
            mypy
            (zoektMcpFor pkgs)
          ]
        );

      docsFor =
        pkgs:
        pkgs.stdenv.mkDerivation {
          pname = "zoekt-mcp-docs";
          version = "0.4.2";
          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./docs
              ./STANDARDS.md
            ];
          };
          npmRoot = "docs";
          npmDeps = pkgs.fetchNpmDeps {
            src = ./docs;
            hash = "sha256-X2Zm1kVzN+q2LHeY+37tJaPv+XsNUVEz4lVGgovH3x0=";
          };
          nativeBuildInputs = [
            pkgs.nodejs_22
            pkgs.npmHooks.npmConfigHook
          ];
          buildPhase = ''
            runHook preBuild
            cd docs
            npm run build
            runHook postBuild
          '';
          installPhase = ''
            cp -r build $out
          '';
        };

      docsServeFor =
        pkgs:
        pkgs.writeShellApplication {
          name = "zoekt-mcp-docs-serve";
          runtimeInputs = [ pkgs.python3 ];
          text = ''
            port="''${PORT:-3000}"
            echo "zoekt-mcp docs: http://127.0.0.1:$port   (Ctrl-C to stop)"
            echo "from a laptop: gcloud compute ssh <vm> -- -N -L $port:localhost:$port"
            exec python3 -m http.server --bind 127.0.0.1 "$port" --directory ${docsFor pkgs}
          '';
        };

      devTools =
        pkgs: with pkgs; [
          (shacFor pkgs)
          (shacMcpFor pkgs)
          (pythonFor pkgs)
          (zoektMcpFor pkgs)
          ruff
          nixfmt
          statix
          deadnix
          yamllint
          nodejs_22
          prettier
          just
          git
        ];

      mkCheck =
        pkgs: name: script:
        pkgs.runCommand "check-${name}"
          {
            nativeBuildInputs = devTools pkgs;
          }
          ''
            cp -r ${self} src
            chmod -R u+w src
            cd src
            export HOME="$TMPDIR/home" LANG=C.UTF-8 TZ=UTC
            mkdir -p "$HOME"
            ${script}
            touch $out
          '';
    in
    {
      packages = forAllSystems (pkgs: {
        default = zoektMcpFor pkgs;
        zoekt-mcp = zoektMcpFor pkgs;
        shac = shacFor pkgs;
        shac-mcp = shacMcpFor pkgs;
        docs = docsFor pkgs;
      });

      apps = forAllSystems (pkgs: {
        docs-serve = {
          type = "app";
          program = "${docsServeFor pkgs}/bin/zoekt-mcp-docs-serve";
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = devTools pkgs;
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);

      checks = forAllSystems (
        pkgs:
        {
          docs = docsFor pkgs;
          package = zoektMcpFor pkgs;
        }
        // lib.mapAttrs (mkCheck pkgs) {
          shac = ''
            shac check --all
          '';
          shac-tests = ''
            shac test
          '';
          shac-mcp-smoke = ''
            printf '%s\n%s\n' \
              '{"jsonrpc":"2.0","id":1,"method":"initialize"}' \
              '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"shac_list_rules","arguments":{}}}' \
              | shac-mcp | python3 -c '
            import json, sys
            msgs = [json.loads(l) for l in sys.stdin if l.strip()]
            payload = json.loads(msgs[-1]["result"]["content"][0]["text"])
            assert not msgs[-1]["result"]["isError"], payload
            assert payload["tested_rule_count"] >= 10, payload
            '
          '';
          python-tests = ''
            pytest -p randomly tests/test_client_unit.py tests/test_server_shaping.py tests/test_fuzz_properties.py --cov=zoekt_mcp --cov-branch --cov-report=term-missing --cov-fail-under=100
            pytest -p randomly tests/test_client_unit.py tests/test_server_shaping.py tests/test_fuzz_properties.py --cov=zoekt_mcp --cov-branch --cov-report=term-missing --cov-fail-under=100
          '';
        }
      );
    };
}
