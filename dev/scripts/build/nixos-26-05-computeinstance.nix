{ modulesPath, pkgs, ... }:

{
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
  ];

  system.stateVersion = "26.05";

  networking.hostName = "nixos-computeinstance";
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.enable = true;

  services.cloud-init.enable = true;
  services.cloud-init.network.enable = true;
  services.cloud-init.settings = {
    datasource_list = [ "NoCloud" ];
    system_info.default_user = {
      name = "nixos";
      groups = [ "wheel" ];
      sudo = "ALL=(ALL) NOPASSWD:ALL";
      shell = "/bin/bash";
      lock_passwd = true;
    };
  };

  services.openssh.enable = true;
  services.openssh.settings.PasswordAuthentication = false;

  security.sudo.enable = true;
  security.sudo.wheelNeedsPassword = false;
  users.groups.sudo = { };
  users.groups.wheel = { };

  environment.systemPackages = with pkgs; [
    cloud-init
    curl
    jq
    vim
  ];

  # ComputeInstance cloud-init uses /bin/bash like the other catalog images.
  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${pkgs.bashInteractive}/bin/bash"
  ];

  boot.growPartition = true;
  fileSystems."/".autoResize = true;

  virtualisation.diskSize = 12288;
}
