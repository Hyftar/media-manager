{ config, pkgs, ... }:
let
  paths = config.cia.paths;
  secret = name: config.sops.placeholder."owncloud/${name}";

  # The owncloud/server image runs as www-data and chowns its data volume to
  # www-data:root on every start.
  wwwDataUid = 33;
in
{
  systemd.tmpfiles.rules = [
    "d ${paths.cloud} 0750 ${toString wwwDataUid} root -"
    "d ${paths.config}/owncloud 0750 root root -"
  ];

  sops.secrets = {
    "owncloud/admin_password".sopsFile = ../secrets/owncloud.yaml;
    "owncloud/db_password".sopsFile = ../secrets/owncloud.yaml;
    "owncloud/db_root_password".sopsFile = ../secrets/owncloud.yaml;
  };

  sops.templates."owncloud.env".content = ''
    OWNCLOUD_ADMIN_PASSWORD=${secret "admin_password"}
    OWNCLOUD_DB_PASSWORD=${secret "db_password"}
    MARIADB_PASSWORD=${secret "db_password"}
    MARIADB_ROOT_PASSWORD=${secret "db_root_password"}
  '';

  cia.stacks.owncloud = {
    source = ../stacks/owncloud;
    dependsOn = [ "core" ];
    env = {
      OWNCLOUD_DOMAIN = "cloud.grosluxe.ca";
      OWNCLOUD_DATA_DIR = paths.cloud;
      OWNCLOUD_DB_DIR = "${paths.config}/owncloud/mariadb";
      INTAKE_DIR = paths.intake;
      MEDIA_DIR = paths.media;
      MEDIA_GID = config.users.groups.media.gid;
      PROXY_IP = config.cia.proxyIp;
    };
    secrets."secrets.env" = config.sops.templates."owncloud.env".path;
    secretsOwner = "arcane";
  };

  systemd.services.owncloud-scan = {
    description = "Index new files in ownCloud's external storage";
    after = [ "stack-owncloud.service" ];
    requires = [ "stack-owncloud.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.docker}/bin/docker exec -u www-data owncloud occ files:scan --all --quiet";
    };
  };

  systemd.timers.owncloud-scan = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 02:00:00";
      Persistent = true;
      AccuracySec = "1h";
    };
  };
}
