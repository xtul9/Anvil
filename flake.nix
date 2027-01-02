{
  description = "NWN.Anvil, nwserver, and NWNX:EE packaged for Nix";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };

      nwnxImage = pkgs.dockerTools.pullImage {
        imageName = "nwnxee/unified";
        imageDigest = "sha256:a9ec72f6795e4b59654226adb2536fb78ff5712a8815b8de923ca3dbab9afc48";
        hash = "sha256-EJrMCUNLockiYRPjKlZDCy6aMrVER9CXdwnI0YGGQ80=";
        finalImageName = "nwnxee/unified";
        finalImageTag = "3d4c4e1";
      };

      nwnxRootfs = pkgs.runCommand "nwnxee-unified-3d4c4e1-nwn"
        {
          nativeBuildInputs = [
            pkgs.gnutar
            pkgs.jq
          ];
        }
        ''
          mkdir -p img rootfs
          tar -xf ${nwnxImage} -C img
          for layer in $(jq -r '.[0].Layers[]' img/manifest.json); do
            tar -xf "img/$layer" -C rootfs --wildcards 'nwn' 'nwn/*' 2>/dev/null || true
          done
          mkdir -p "$out"
          cp -a rootfs/nwn/. "$out/"
        '';

      nwserver = pkgs.stdenv.mkDerivation {
        pname = "nwserver";
        version = "8193.37.17-3d4c4e1";
        dontUnpack = true;

        nativeBuildInputs = [ pkgs.autoPatchelfHook ];
        buildInputs = [ pkgs.stdenv.cc.cc.lib ];

        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          cp -a ${nwnxRootfs}/data "$out/data"
          chmod -R u+w "$out"
          chmod +x "$out/data/bin/linux-amd64/nwserver"
          cat > "$out/bin/nwserver" <<EOF
          #!/bin/sh
          cd "$out/data/bin/linux-amd64"
          exec ./nwserver "\$@"
          EOF
          chmod +x "$out/bin/nwserver"
          runHook postInstall
        '';
      };

      nwnx = pkgs.stdenv.mkDerivation {
        pname = "nwnx";
        version = "3d4c4e1";
        dontUnpack = true;

        nativeBuildInputs = [ pkgs.autoPatchelfHook ];
        buildInputs = [ pkgs.stdenv.cc.cc.lib ];
        # Unused optional plugins (e.g. SQL/Web/Metrics) may reference libs not loaded when NWNX_CORE_SKIP_ALL=y.
        autoPatchelfIgnoreMissingDeps = [ "*" ];

        installPhase = ''
          runHook preInstall
          mkdir -p "$out/nwnx"
          cp -a ${nwnxRootfs}/nwnx/. "$out/nwnx/"
          chmod -R u+w "$out/nwnx"
          rm -f "$out/nwnx/NWNX_Ruby.so" "$out/nwnx/NWNX_SpellChecker.so"
          runHook postInstall
        '';
      };

      anvil = pkgs.buildDotnetModule rec {
        pname = "NWN.Anvil";
        version = "8193.37.4-sow.8";
        src = self;

        projectFile = "NWN.Anvil/NWN.Anvil.csproj";
        nugetDeps = ./nuget-deps.json;

        dotnet-sdk = pkgs.dotnetCorePackages.sdk_10_0;
        dotnet-runtime = pkgs.dotnetCorePackages.runtime_10_0;
        dotnetFlags = [
          "-p:EnableSourceLink=false"
          "-p:SourceRevisionId=${self.shortRev or "nix"}"
          # nixpkgs passes "-sow.6" as a fourth version number. The released package has .0, and
          # PluginManager warns about every plugin whose Anvil reference is not the server's version.
          "-p:AssemblyVersion=${pkgs.lib.head (pkgs.lib.splitString "-" version)}.0"
        ];

        installPhase = ''
          runHook preInstall
          mkdir -p "$out/lib/anvil"
          cp -r NWN.Anvil/bin/Release/net10.0/. "$out/lib/anvil/"
          runHook postInstall
        '';
      };

      anvil-server = pkgs.writeShellApplication {
        name = "anvil-server";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gawk
        ];
        text = ''
          ROHOMEPATH="''${NWN_HOME:-$PWD/nwn-home}"
          HOMEPATH="''${NWN_RUN:-$PWD/nwn-run}"
          mkdir -p "$ROHOMEPATH" "$HOMEPATH"

          for p in anvil database hak modules nwsync override portraits saves servervault tlk development; do
            if [ ! -d "$ROHOMEPATH/$p" ]; then mkdir -p "$ROHOMEPATH/$p"; fi
            if [ ! -e "$HOMEPATH/$p" ]; then ln -s "$ROHOMEPATH/$p" "$HOMEPATH/"; fi
          done
          for p in dialog.tlk dialogf.tlk; do
            if [ -e "$ROHOMEPATH/$p" ] && [ ! -e "$HOMEPATH/$p" ]; then
              ln -s "$ROHOMEPATH/$p" "$HOMEPATH/"
            fi
          done
          if [ -e "$ROHOMEPATH/settings.tml" ] && [ ! -e "$HOMEPATH/settings.tml" ]; then
            ln -s "$ROHOMEPATH/settings.tml" "$HOMEPATH/"
          fi
          if [ -f "$ROHOMEPATH/nwn.ini" ] && [ ! -f "$HOMEPATH/nwn.ini" ]; then
            cp -f "$ROHOMEPATH/nwn.ini" "$HOMEPATH/nwn.ini"
          fi
          if [ -f "$ROHOMEPATH/nwnplayer.ini" ] && [ ! -f "$HOMEPATH/nwnplayer.ini" ]; then
            cp -f "$ROHOMEPATH/nwnplayer.ini" "$HOMEPATH/nwnplayer.ini"
          fi
          if [ -f "$ROHOMEPATH/cryptographic_secret" ] && [ ! -f "$HOMEPATH/cryptographic_secret" ]; then
            cp -a "$ROHOMEPATH/cryptographic_secret" "$HOMEPATH/"
          fi

          export DOTNET_ROOT="''${DOTNET_ROOT:-${pkgs.dotnetCorePackages.runtime_10_0}/share/dotnet}"
          export DOTNET_OPENSSL_VERSION_OVERRIDE="''${DOTNET_OPENSSL_VERSION_OVERRIDE:-1.1}"

          export NWNX_CORE_LOAD_PATH="''${NWNX_CORE_LOAD_PATH:-${nwnx}/nwnx/}"
          export NWNX_DOTNET_SKIP="''${NWNX_DOTNET_SKIP:-n}"
          export NWNX_SWIG_DOTNET_SKIP="''${NWNX_SWIG_DOTNET_SKIP:-n}"
          export NWNX_DOTNET_ASSEMBLY="''${NWNX_DOTNET_ASSEMBLY:-${anvil}/lib/anvil/NWN.Anvil}"
          export NWNX_DOTNET_ENTRYPOINT="''${NWNX_DOTNET_ENTRYPOINT:-Anvil.AnvilCore}"
          export NWNX_DOTNET_METHOD="''${NWNX_DOTNET_METHOD:-Bootstrap}"
          export NWNX_DOTNET_NEW_BOOTSTRAP="''${NWNX_DOTNET_NEW_BOOTSTRAP:-true}"
          export NWNX_SERVERLOGREDIRECTOR_SKIP="''${NWNX_SERVERLOGREDIRECTOR_SKIP:-n}"
          export NWNX_CORE_LOG_LEVEL="''${NWNX_CORE_LOG_LEVEL:-6}"
          export NWNX_SERVERLOGREDIRECTOR_LOG_LEVEL="''${NWNX_SERVERLOGREDIRECTOR_LOG_LEVEL:-6}"
          export NWNX_CORE_SKIP_ALL="''${NWNX_CORE_SKIP_ALL:-y}"

          args=()
          if [ -n "''${NWN_MODULEURL:-}" ]; then
            args+=("-moduleurl" "$NWN_MODULEURL")
          else
            args+=("-module" "''${NWN_MODULE:-DockerDemo}")
          fi
          if [ -n "''${NWN_NWSYNCURL:-}" ]; then args+=("-nwsyncurl" "$NWN_NWSYNCURL"); fi
          if [ -n "''${NWN_NWSYNCHASH:-}" ]; then args+=("-nwsynchash" "$NWN_NWSYNCHASH"); fi
          if [ -n "''${NWN_MODULEHASH:-}" ]; then args+=("-modulehash" "$NWN_MODULEHASH"); fi
          if [ "''${NWN_INTERACTIVE:-$([ -t 0 ] && echo y || echo n)}" = "y" ]; then
            args+=("-interactive")
          fi

          cd "${nwserver}/data/bin/linux-amd64"
          export LD_PRELOAD="${nwnx}/nwnx/NWNX_Core.so''${LD_PRELOAD:+:$LD_PRELOAD}"
          # shellcheck disable=SC2086
          exec ./nwserver \
            -userdirectory "$HOMEPATH" \
            ''${NWN_EXTRA_ARGS:-} \
            -port "''${NWN_PORT:-5121}" \
            -servername "''${NWN_SERVERNAME:-Anvil Nix Server}" \
            -publicserver "''${NWN_PUBLICSERVER:-0}" \
            -maxclients "''${NWN_MAXCLIENTS:-96}" \
            -minlevel "''${NWN_MINLEVEL:-1}" \
            -maxlevel "''${NWN_MAXLEVEL:-40}" \
            -pauseandplay "''${NWN_PAUSEANDPLAY:-1}" \
            -pvp "''${NWN_PVP:-2}" \
            -servervault "''${NWN_SERVERVAULT:-1}" \
            -elc "''${NWN_ELC:-1}" \
            -ilr "''${NWN_ILR:-1}" \
            -gametype "''${NWN_GAMETYPE:-0}" \
            -oneparty "''${NWN_ONEPARTY:-0}" \
            -difficulty "''${NWN_DIFFICULTY:-3}" \
            -autosaveinterval "''${NWN_AUTOSAVEINTERVAL:-0}" \
            -playerpassword "''${NWN_PLAYERPASSWORD:-}" \
            -dmpassword "''${NWN_DMPASSWORD:-}" \
            -adminpassword "''${NWN_ADMINPASSWORD:-}" \
            -reloadwhenempty "''${NWN_RELOADWHENEMPTY:-0}" \
            "''${args[@]}" \
            "$@"
        '';
      };
    in
    {
      packages.${system} = {
        inherit
          nwserver
          nwnx
          anvil
          anvil-server
          ;
        default = anvil-server;
      };
    };
}
