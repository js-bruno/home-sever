{ ... }:
{
  services.openssh = {
    enable = true;
    openFirewall = false; # 2222 fica só na LAN via extraInputRules
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
      KbdInteractiveAuthentication = false;
      AllowUsers = [ "gipsydanger" ];
    };
    ports = [ 2222 ];
  };
  # 2222 fica liberado só na LAN (192.168.15.0/24) via extraInputRules em wireguard-vps.nix.
}
