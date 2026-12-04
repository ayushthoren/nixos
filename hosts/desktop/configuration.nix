{ config, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/core
    ../../modules/desktop
    ../../home
  ];

  # Network hostname (can be anything)
  networking.hostName = "x";
  
  # Desktop-only: enable random MAC for WiFi scans and connections
  networking.networkmanager.wifi = {
    macAddress = "random";
    scanRandMacAddress = true;
  };
  
  # Set environment variable to track flake config name
  environment.sessionVariables = {
    NIXOS_FLAKE_HOST = "desktop";
  };

  cachyosKernel = {
    enable = true;
    variant = "zen4";
  };
  eac.enable = true;
  secrets.enable = true;
  nvidia.enable = true;
  ollama.enable = true;

  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    powerManagement.enable = false;
    powerManagement.finegrained = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

}
