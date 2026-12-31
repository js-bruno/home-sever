{ lib, ... }:
{
  networking = {
    hostName = "shatterdome";
    useDHCP = false;
    interfaces.enp3s0 = {
      useDHCP = false;
      ipv4.addresses = [{
        address = "192.168.15.50";
        prefixLength = 24;
      }];
    };
    defaultGateway = "192.168.15.1";
    nameservers = [ "1.1.1.1" "8.8.8.8" ];
    # 53: dnsmasq (LAN); 80/443/2096: públicos via LAN+túnel; 3000: jogo Habbo (mantido global).
    # 2222 (SSH), 3306 (MySQL) e 25565 (Minecraft) ficam só na LAN via extraInputRules em wireguard-vps.nix.
    # mkForce porque o módulo habbo adiciona 80/443/3000/2096/3306 globalmente e o ssh abriria 2222.
    firewall.allowedTCPPorts = lib.mkForce [ 53 80 443 2096 3000 ];
    networkmanager.enable = false;
    wireless = {
      enable = true;
      interfaces = [ "wlp2s0" ];
    };
  };


}

