{ pkgs, ... }:
{
  systemd.services.smartctl-api = {
    description = "Local JSON API for SMART disk health (Glance)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    path = [ pkgs.smartmontools ];

    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.python3}/bin/python3 ${./smartctl-api.py}";
      Restart = "on-failure";
      RestartSec = 5;

      DynamicUser = true;
      PrivateTmp = true;
      PrivateDevices = false;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictAddressFamilies = [ "AF_INET" "AF_UNIX" ];

      AmbientCapabilities = [ "CAP_SYS_RAWIO" "CAP_SYS_ADMIN" ];
      CapabilityBoundingSet = [ "CAP_SYS_RAWIO" "CAP_SYS_ADMIN" ];
      DevicePolicy = "closed";
      DeviceAllow = [ "block-blkext rw" "block-sd rw" "char-nvme rw" ];
      SupplementaryGroups = [ "disk" ];
    };
  };
}
