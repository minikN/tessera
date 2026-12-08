{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  undmg,
  ungoogled-chromium,
  commandLineArgs ? "",
}:

let
  version = "157.0.8103.78-1.1";
  sources = {
    aarch64-darwin = {
      arch = "arm64";
      hash = "sha256-vf4O5R5Ht/9JyUd4xtmtsIpibfvWCJVwu7tFVBDxpBo=";
    };
  };

  darwin = lib.makeOverridable (
    {
      commandLineArgs ? "",
    }:
    let
      source = sources.${stdenvNoCC.hostPlatform.system} or (throw "Unsupported macOS system");
    in
    stdenvNoCC.mkDerivation {
      pname = "tessera-ungoogled-chromium";
      inherit version;

      src = fetchurl {
        inherit (source) hash;
        url = "https://github.com/ungoogled-software/ungoogled-chromium-macos/releases/download/${version}/ungoogled-chromium_${version}_${source.arch}-macos.dmg";
      };

      sourceRoot = ".";
      nativeBuildInputs = [
        makeWrapper
        undmg
      ];

      # Keep the upstream app's signature and notarization intact.
      dontPatchShebangs = true;

      installPhase = ''
        runHook preInstall

        mkdir -p $out/Applications $out/bin
        cp -R Chromium.app $out/Applications/
        makeWrapper $out/Applications/Chromium.app/Contents/MacOS/Chromium $out/bin/chromium ${
          lib.optionalString (commandLineArgs != "") "--add-flags ${lib.escapeShellArg commandLineArgs}"
        }

        runHook postInstall
      '';

      meta = {
        description = "Chromium, with dependencies on Google web services removed";
        homepage = "https://github.com/ungoogled-software/ungoogled-chromium-macos";
        license = lib.licenses.bsd3;
        mainProgram = "chromium";
        platforms = builtins.attrNames sources;
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      };
    }
  ) { inherit commandLineArgs; };
in
if stdenvNoCC.hostPlatform.isDarwin then
  darwin
else if commandLineArgs != "" then
  ungoogled-chromium.override { inherit commandLineArgs; }
else
  ungoogled-chromium
