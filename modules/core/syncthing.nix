{ config, username, ... }:

{
  services.syncthing = {
    enable = true;
    user = username;
    group = "users";
    dataDir = "/home/${username}";

    guiAddress = "127.0.0.1:8384";
    openDefaultPorts = false;

    overrideDevices = false;
    overrideFolders = false;

    settings = {
      options = {
        listenAddresses = [ "tcp://0.0.0.0:22000" ];
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        startBrowser = false;
        urAccepted = -1;
        crashReportingEnabled = false;
      };

      devices.optiplex = {
        id = "FWW6D5E-KQH5CAG-URGBJ2B-IAT5CVV-SRBZWUJ-YDMFTBW-HZK3AH4-R2UELQL";
        addresses = [ "tcp://100.100.1.1:22000" ];
      };
    };
  };
}
