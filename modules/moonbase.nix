# Moonbase, the server plugin for the Moonfin clients, installed into Emby.
# https://github.com/Moonfin-Client/Plugin
#
# The release zip (Emby.Plugins.Moonfin.dll + web/) is copied into Emby's
# plugins folder before the media stack starts. To upgrade, bump `version` and
# replace `hash` (`nix store prefetch-file --unpack <url>`); the deploy copies
# the new files and restarts Emby. The plugin's own data and settings live in
# plugins/configurations/ and are left alone.
{ config, pkgs, ... }:
let
  version = "3.2.0";

  moonbase = pkgs.fetchzip {
    url = "https://github.com/Moonfin-Client/Plugin/releases/download/${version}/Moonfin.Emby-${version}.0.zip";
    hash = "sha256-Ei1vJpR66yfdvCNqeQg94PTTTKQdldp+qS+OAbUvl9U=";
    stripRoot = false;
  };

  pluginsDir = "${config.cia.paths.config}/emby/config/plugins";
  docker = "${pkgs.docker}/bin/docker";
in
{
  systemd.services.emby-moonbase = {
    description = "Install the Moonbase plugin ${version} into Emby";
    after = [ "docker.service" "systemd-tmpfiles-setup.service" ];
    before = [ "stack-media.service" ];
    wantedBy = [ "stack-media.service" ];
    path = [ pkgs.rsync ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -euo pipefail
      install -d -o emby -g media -m 0770 ${pluginsDir}

      copy() {
        rsync -rt --checksum --delete --itemize-changes \
          --chown=emby:media --chmod=D770,F660 "$@"
      }
      changes=$(
        copy ${moonbase}/Emby.Plugins.Moonfin.dll ${pluginsDir}/
        copy ${moonbase}/web/ ${pluginsDir}/web/
      )

      # Emby only loads plugins at startup. On boot it isn't running yet and
      # picks the files up when the media stack starts.
      if [[ -n "$changes" ]] \
        && [[ "$(${docker} inspect -f '{{.State.Running}}' emby 2>/dev/null)" == true ]]; then
        echo "Moonbase files changed, restarting Emby"
        ${docker} restart emby
      fi
    '';
  };
}
