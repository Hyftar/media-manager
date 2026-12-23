# Immich's plugin folder: $out/<plugin>/{manifest.json,plugin.wasm}, with one
# plugin per subdirectory. Files are copied because symlinks to the Nix store
# would be broken inside the container.
{ lib, callPackage, runCommand }:
let
  plugins = lib.mapAttrs (name: _: callPackage (./. + "/${name}") { }) (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./.)
  );
in
runCommand "immich-plugins" { } ''
  mkdir -p $out
  ${lib.concatStrings (lib.mapAttrsToList (name: plugin: "cp -r ${plugin} $out/${name}\n") plugins)}
''
