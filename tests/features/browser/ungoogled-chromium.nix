{
  lib,
  platform,
  check,
  expect,
  ...
}:

let
  chromiumWebStore = {
    id = "ocaahdebbfolfmndjeplogmgcagdmblk";
    version = "1.5.5.4";
  };
  webStoreFlag = "--extension-mime-request-handling=always-prompt-for-install";
  extensionManifest =
    home: id:
    if platform == "darwin" then
      "Library/Application Support/Chromium/External Extensions/${id}.json"
    else
      "${home.xdg.configHome}/chromium/External Extensions/${id}.json";
  webStoreManifest = home: extensionManifest home chromiumWebStore.id;
  mimeTypes = [
    "text/html"
    "text/xml"
    "application/xhtml+xml"
    "x-scheme-handler/http"
    "x-scheme-handler/https"
    "x-scheme-handler/about"
  ];
in
{
  default-browser = check {
    inherit platform;
    features.chromium = {
      enable = true;
      defaultBrowser = true;
      commandLineArgs = [ "--force-dark-mode" ];
    };
    assertions =
      { config, home }:
      let
        finalPackage = home.programs.chromium.finalPackage;
      in
      [
        {
          assertion = finalPackage.outPath != config.features.chromium.package.outPath;
          message = "Chromium command-line arguments did not produce a wrapped package";
        }
        {
          assertion = home.home.sessionVariables.BROWSER == lib.getExe finalPackage;
          message = "BROWSER does not launch Chromium with its configured arguments";
        }
        {
          assertion =
            config.globals.apps.browser == lib.getExe finalPackage
            && home.globals.apps.browser == config.globals.apps.browser;
          message = "globals.apps.browser does not match Chromium's wrapped package";
        }
        {
          assertion =
            if platform == "nixos" then
              lib.all (
                type: home.xdg.mimeApps.defaultApplications.${type} == [ "chromium-browser.desktop" ]
              ) mimeTypes
            else
              home.xdg.mimeApps.defaultApplications == { };
          message = "Chromium's default-browser MIME associations are incorrect for ${platform}";
        }
      ];
    script =
      { home, ... }:
      ''
        output="$(${lib.getExe home.programs.chromium.finalPackage} --version)"
        case "$output" in
          *Chromium*) ;;
          *) printf 'Unexpected Chromium version output: %s\n' "$output" >&2; exit 1 ;;
        esac
        touch $out
      '';
  };

  extension-forms = check {
    inherit platform;
    features =
      { pkgs, ... }:
      {
        chromium = {
          enable = true;
          extensions = [
            pkgs.tessera.chromium.uBlockOriginLite
            { inherit (pkgs.tessera.chromium.chromeWebStore) id crxPath version; }
          ];
        };
      };
    assertions =
      { home, ... }:
      let
        readManifest =
          id:
          let
            path = extensionManifest home id;
          in
          builtins.fromJSON (builtins.unsafeDiscardStringContext home.home.file.${path}.text);
        lite = readManifest "ddkjiahejlhfcafbddmgiahcphecmpfh";
        inline = readManifest chromiumWebStore.id;
      in
      [
        {
          assertion = lite.external_version == "2026.1204.2038" && lib.hasSuffix ".crx" lite.external_crx;
          message = "The uBlockOriginLite package did not produce a local CRX descriptor";
        }
        {
          assertion =
            inline.external_version == chromiumWebStore.version
            && lib.hasSuffix ".crx" inline.external_crx
            && !(inline ? external_update_url);
          message = "An inline extension attrset did not produce a local CRX descriptor";
        }
      ];
  };

  rejects-update-url = expect {
    inherit platform;
    features.chromium = {
      enable = true;
      extensions = [
        {
          id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
          updateUrl = "https://example.com/extension/updates.xml";
        }
      ];
    };
    messages = [ "features.chromium.extensions entries must provide id, crxPath, and version" ];
  };

  chrome-web-store = check {
    inherit platform;
    features.chromium = {
      enable = true;
      chromeWebStore = true;
    };
    assertions =
      { config, home }:
      let
        manifestPath = webStoreManifest home;
        manifest = builtins.fromJSON (
          builtins.unsafeDiscardStringContext home.home.file.${manifestPath}.text
        );
        finalPackage = home.programs.chromium.finalPackage;
      in
      [
        {
          assertion =
            manifest.external_version == chromiumWebStore.version
            && lib.hasSuffix ".crx" manifest.external_crx
            && !(manifest ? external_update_url);
          message = "Chromium Web Store does not use its local release CRX";
        }
        {
          assertion = lib.elem webStoreFlag home.programs.chromium.commandLineArgs;
          message = "Chromium Web Store does not enable extension MIME request handling";
        }
        {
          assertion =
            finalPackage.outPath != config.features.chromium.package.outPath
            && config.globals.apps.browser == lib.getExe finalPackage
            && home.globals.apps.browser == config.globals.apps.browser;
          message = "Chromium Web Store flag is missing from the browser wrapper";
        }
      ];
    script =
      { home, ... }:
      let
        manifestPath = webStoreManifest home;
        manifest = builtins.fromJSON (
          builtins.unsafeDiscardStringContext home.home.file.${manifestPath}.text
        );
        webStore = lib.head (
          builtins.filter (extension: extension.id == chromiumWebStore.id) home.programs.chromium.extensions
        );
      in
      ''
        test -s ${lib.escapeShellArg webStore.crxPath}
        output="$(${lib.getExe home.programs.chromium.finalPackage} --version)"
        case "$output" in
          *Chromium*) ;;
          *) printf 'Unexpected Chromium version output: %s\n' "$output" >&2; exit 1 ;;
        esac

        touch $out
      '';
  };

  not-default-browser = check {
    inherit platform;
    features.chromium.enable = true;
    assertions =
      { home, ... }:
      [
        {
          assertion = !(home.home.sessionVariables ? BROWSER);
          message = "Chromium sets BROWSER without defaultBrowser enabled";
        }
        {
          assertion = lib.hasSuffix "/bin/chromium" home.globals.apps.browser;
          message = "Chromium does not register globals.apps.browser";
        }
        {
          assertion = !(builtins.hasAttr (webStoreManifest home) home.home.file);
          message = "Chromium Web Store is installed without chromeWebStore enabled";
        }
        {
          assertion = !(lib.elem webStoreFlag home.programs.chromium.commandLineArgs);
          message = "Chromium Web Store flag is set without chromeWebStore enabled";
        }
        {
          assertion = home.xdg.mimeApps.defaultApplications == { };
          message = "Chromium sets default MIME associations without defaultBrowser enabled";
        }
      ];
  };
}
