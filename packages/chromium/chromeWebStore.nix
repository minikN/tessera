{ lib, fetchurl }:

let
  id = "ocaahdebbfolfmndjeplogmgcagdmblk";
  version = "1.5.5.4";
  crxPath = fetchurl {
    name = "tessera-chromium-web-store-${version}.crx";
    url = "https://github.com/NeverDecaf/chromium-web-store/releases/download/v${version}/Chromium.Web.Store.crx";
    hash = "sha256-Y8B1tKJbEa8sU22tGRlG6NlUf5LVtsJXss5BONKZbzI=";
  };
in
lib.extendDerivation true { inherit id version crxPath; } crxPath
