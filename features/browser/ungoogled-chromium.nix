{ lib, mkFeature, ... }:

let
  commandLineArgs =
    cfg:
    cfg.commandLineArgs
    ++ lib.optional cfg.chromeWebStore "--extension-mime-request-handling=always-prompt-for-install";
in
mkFeature {
  name = "chromium";

  doc = {
    summary = "The ungoogled-chromium web browser";
    description = ''
      Installs ungoogled-chromium, a Chromium build without dependencies on
      Google web services. Linux uses nixpkgs' `ungoogled-chromium` package.
      macOS uses the signed and notarized application from the
      [ungoogled-chromium-macos releases](https://github.com/ungoogled-software/ungoogled-chromium-macos/releases).
      Sets `globals.apps.browser` so other features can launch Chromium.

      Dictionaries, native messaging hosts and command-line arguments are
      managed through Home Manager. With `defaultBrowser`, Chromium is exported
      as `$BROWSER`; on Linux it also becomes the default application for HTML
      and web URLs.

      `chromeWebStore` installs the [Chromium Web Store
      extension](https://github.com/NeverDecaf/chromium-web-store) from its
      release CRX; the extension's own update manifest handles subsequent
      updates. It also launches Chromium with
      `--extension-mime-request-handling=always-prompt-for-install`, equivalent
      to setting `chrome://flags/#extension-mime-request-handling` to `Always
      prompt for install`.

      ## Adding extensions

      Tessera provides the following extensions:
      - uBlockOriginLite

      They can be installed via the `extensions` option, using
      `pkgs.tessera.chromium.<extName>`

      Custom extensions can also be instaelled. They are attrsets with `id`,
      `version`, and a local `crxPath`; `crxPath` can be a path or a `pkgs.fetchurl`
      result. Bare Web Store IDs and `updateUrl`-only attrsets are deliberately
      unsupported because ungoogled-chromium does not reliably install their
      update-only external descriptors.

      ```nix
      features.chromium = {
        enable = true;
        defaultBrowser = true;
        chromeWebStore = true;
        commandLineArgs = [ "--force-dark-mode" ];
        extensions = [
          pkgs.tessera.chromium.uBlockOriginLite
          {
            id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
            version = "1.2.3";
            crxPath = ./extension.crx;
          }
        ];
      };
      ```

      A CRX can also be downloaded directly into the Nix store by inlining
      `pkgs.fetchurl`:

      ```nix
      features.chromium.extensions = [
        {
          id = "ddkjiahejlhfcafbddmgiahcphecmpfh";
          version = "2026.1204.2038";
          crxPath = pkgs.fetchurl {
            name = "ublock-origin-lite.crx";
            url = "https://clients2.google.com/service/update2/crx?response=redirect&acceptformat=crx2,crx3&prodversion=157.0&x=id%3Dddkjiahejlhfcafbddmgiahcphecmpfh%26installsource%3Dondemand%26uc";
            hash = "sha256-Q/i/59hP+BVroL4XuU2Z2UsPdvRHfKFNCHEgb597fR8=";
          };
        }
      ];
      ```

      Chromium Web Store can update Chrome Web Store extensions installed this
      way. Extensions not listed in the Chrome Web Store need an `update_url`
      in their own manifest to be updateable.
    '';
  };

  options =
    { config, pkgs, ... }:
    {
      package = lib.mkOption {
        type = lib.types.package;
        default =
          if config.globals.platform == "darwin" then
            pkgs.callPackage ../../packages/browser/ungoogled-chromium.nix { }
          else
            pkgs.ungoogled-chromium;
        defaultText = lib.literalMD "nixpkgs' `ungoogled-chromium` on Linux, the packaged ungoogled-chromium-macos release on macOS";
        description = "Chromium package for the current platform";
      };
      defaultBrowser = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = "Whether to make Chromium the default web browser";
      };
      chromeWebStore = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          Whether to install the Chromium Web Store extension. This is specific to `ungoogled-chromium`. If another package, like
          `chromium` is used, this option needs to be disabled.
        '';
      };
      commandLineArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "--force-dark-mode" ];
        description = "Command-line arguments passed to Chromium";
      };
      extensions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
        example = lib.literalExpression "[ pkgs.tessera.chromium.uBlockOriginLite ]";
        description = "Chromium extension packages or attrsets with id, crxPath, and version";
      };
      dictionaries = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
        example = lib.literalExpression "[ pkgs.hunspellDictsChromium.en_US ]";
        description = "Chromium spell-checking dictionaries";
      };
      nativeMessagingHosts = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
        example = lib.literalExpression "[ pkgs.keepassxc ]";
        description = "Native messaging hosts available to Chromium";
      };
    };

  globals =
    { config, ... }:
    let
      cfg = config.features.chromium;
      finalPackage =
        let
          args = commandLineArgs cfg;
        in
        if args != [ ] then
          cfg.package.override { commandLineArgs = lib.concatStringsSep " " args; }
        else
          cfg.package;
    in
    {
      apps.browser = lib.mkIf cfg.enable (lib.getExe finalPackage);
    };

  home =
    { config, pkgs, ... }:
    let
      cfg = config.features.chromium;
      extensionPackages = {
        uBlockOriginLite = pkgs.callPackage ../../packages/chromium/uBlockOriginLite.nix { };
        chromeWebStore = pkgs.callPackage ../../packages/chromium/chromeWebStore.nix { };
      };
      validExtension = extension: extension ? id && extension ? crxPath && extension ? version;
      normalizeExtension =
        extension:
        {
          inherit (extension) id;
        }
        // lib.optionalAttrs (extension ? crxPath) { inherit (extension) crxPath; }
        // lib.optionalAttrs (extension ? version) { inherit (extension) version; };
      extensions =
        map normalizeExtension cfg.extensions
        ++ lib.optional cfg.chromeWebStore (normalizeExtension extensionPackages.chromeWebStore);
    in
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = lib.all validExtension cfg.extensions;
            message = "features.chromium.extensions entries must provide id, crxPath, and version; bare IDs and updateUrl are not supported";
          }
        ];
        programs.chromium = {
          enable = true;
          inherit (cfg)
            package
            dictionaries
            nativeMessagingHosts
            ;
          commandLineArgs = commandLineArgs cfg;
          inherit extensions;
        };
      }

      (lib.mkIf cfg.defaultBrowser (
        lib.mkMerge [
          {
            home.sessionVariables.BROWSER = config.globals.apps.browser;
          }
          (lib.mkIf (config.globals.platform == "nixos") {
            xdg.mimeApps.defaultApplications = lib.genAttrs [
              "text/html"
              "text/xml"
              "application/xhtml+xml"
              "x-scheme-handler/http"
              "x-scheme-handler/https"
              "x-scheme-handler/about"
            ] (lib.const "chromium-browser.desktop");
          })
        ]
      ))
    ];
}
