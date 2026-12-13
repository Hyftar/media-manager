{ config, ... }:
let
  paths = config.cia.paths;
  secret = name: config.sops.placeholder."minecraft/${name}";
in
{
  users.groups = {
    minecraft = { gid = 2012; };
  };

  users.users = {
    minecraft = {
      isSystemUser = true;
      isNormalUser = false;
      createHome = false;
      description = "Minecraft server user";
      group = "minecraft";
      uid = 911;
    };
  };

  systemd.tmpfiles.rules = [
    "d ${paths.config}/minecraft-java 0770 minecraft minecraft -"
    "d ${paths.config}/minecraft-backups 0770 minecraft minecraft -"
  ];

  networking.firewall = {
    allowedTCPPorts = [
      25565 # Java Edition
      19132 # Bedrock (Geyser): NetherNet signaling
    ];
    allowedUDPPorts = [
      19132 # Bedrock (Geyser): gameplay
      24454 # Simple Voice Chat
    ];
  };

  sops.secrets = {
    "minecraft/server_password".sopsFile = ../secrets/minecraft.yaml;
    "minecraft/rcon_password".sopsFile = ../secrets/minecraft.yaml;
  };

  # CFG_* variables fill the ${CFG_*} placeholders in stacks/minecraft/plugins.
  sops.templates."minecraft.env".content = ''
    CFG_SERVER_PASSWORD=${secret "server_password"}
    RCON_PASSWORD=${secret "rcon_password"}
  '';

  cia.stacks.minecraft = {
    source = ../stacks/minecraft;
    env = {
      CONFIG_DIR = paths.config;
      TZ = config.time.timeZone;
      MINECRAFT_UID = config.users.users.minecraft.uid;
      MINECRAFT_GID = config.users.groups.minecraft.gid;
    };
    secrets."secrets.env" = config.sops.templates."minecraft.env".path;
    secretsOwner = "arcane";
  };
}
