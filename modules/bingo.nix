# Continuous deployment of the bingo app, YABET
# (github.com/Hyftar/yet-another-bingo-event-tool), a swarm stack outside
# Arcane: its GitHub Actions deploy each push to main.
# The stack file lives in that repository (deploy/stack.yaml).
#
# The `bingo-deploy` user is in the docker group (root-equivalent), so its
# only SSH key can do nothing but run scripts/bingo-deploy.sh with the SHA
# of a commit on main and the stack settings on stdin: no shell, no
# forwarding, no pty, no other command.
{ config, pkgs, ... }:

let
  # The public half of the key given to GitHub Actions (DEPLOY_SSH_KEY).
  publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHorfWr4C03L4ApG4s8oMrwpxzFlN79NDFurrs1tCdFk bingo deploy";

  bingo-deploy = pkgs.writeShellApplication {
    name = "bingo-deploy";
    runtimeInputs = [
      config.virtualisation.docker.package
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.jq
      pkgs.util-linux # flock
    ];
    text = builtins.readFile ../scripts/bingo-deploy.sh;
  };
in
{
  users.users.bingo-deploy = {
    isSystemUser = true;
    group = "bingo-deploy";
    extraGroups = [ "docker" ];
    home = "/var/lib/bingo-deploy";
    createHome = true;
    # sshd runs the forced command through the login shell: not nologin.
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      ''restrict,command="${bingo-deploy}/bin/bingo-deploy" ${publicKey}''
    ];
  };

  users.groups.bingo-deploy = { };

  # To redeploy by hand: sudo -H -u bingo-deploy bingo-deploy <SHA> < deploy.env
  environment.systemPackages = [ bingo-deploy ];
}
