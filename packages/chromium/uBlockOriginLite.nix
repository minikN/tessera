{ lib, fetchurl }:

let
  id = "ddkjiahejlhfcafbddmgiahcphecmpfh";
  version = "2026.1204.2038";
  crxPath = fetchurl {
    name = "tessera-ublock-origin-lite-${version}.crx";
    url = "https://clients2.google.com/service/update2/crx?response=redirect&acceptformat=crx2,crx3&prodversion=157.0&x=id%3D${id}%26installsource%3Dondemand%26uc";
    hash = "sha256-Q/i/59hP+BVroL4XuU2Z2UsPdvRHfKFNCHEgb597fR8=";
  };
in
lib.extendDerivation true { inherit id version crxPath; } crxPath
