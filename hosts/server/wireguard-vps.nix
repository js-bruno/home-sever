# WireGuard cliente — túnel shatterdome -> VPS (Habbo + ExcaliDash públicos)
#
# A VPS (Debian/Ubuntu) roda nginx + WireGuard server. Serviços expostos
# publicamente:
#   - Habbo/CMS (hotel.thisdev.space -> 10.88.88.2:80 e websocket 2096);
#   - ExcaliDash (draw.thisdev.space -> 10.88.88.2:80, vhost separado).
#
# O vhost draw do nginx local só aceita a VPS (10.88.88.1) e a LAN.
#
# Netdata, Glance, Paperless, MySQL, Minecraft e SSH continuam acessíveis SÓ
# pela LAN (192.168.15.0/24): o firewall local não deixa 10.88.88.1 (VPS)
# alcançá-los. O ExcaliDash é a exceção planejada (vhost draw).
#
# Chaves (gere com: wg genkey | wg pubkey):
#   - PrivateKey do shatterdome -> arquivo /etc/wireguard/wg0.key (fora do store)
#   - publicKey da VPS          -> campo publicKey do peer abaixo
#   - PSK compartilhado         -> /etc/wireguard/wg0.psk
# O script setup-vps-wireguard-nginx.sh (mesma pasta) imprime as chaves na VPS.

{ config, pkgs, lib, ... }:
{
  networking.wireguard.interfaces.wg0 = {
    ips = [ "10.88.88.2/24" ];
    # O caminho VPS <-> shatterdome só passa pacotes de 1408 bytes (medido com
    # `ping -M do -s 1380`, que passa, e 1400, que falha). Com o MTU padrão de
    # 1420 o kernel envia datagramas maiores do que o túnel entrega e os
    # pacotes somem: o SYN/TLS handshake de /api/mcp e /api/health retransmite
    # e a latência oscila entre 0.3s e 11s. 1380 deixa margem para o overhead
    # do WireGuard (32 bytes) e evita a fragmentação silenciosa.
    mtu = 1380;
    listenPort = 51820;
    privateKeyFile = "/etc/wireguard/wg0.key"; # chave privada (fora do nix store)

    peers = [
      {
        # VPS (nginx + proxy reverso)
        publicKey = "bEILjOhsAxTWxlB0di1RzpZAEeUH6ZXn+EV9NP4T9R8=";
        presharedKeyFile = "/etc/wireguard/wg0.psk"; # opcional mas recomendado
        allowedIPs = [ "10.88.88.1/32" ]; # só o IP da VPS — não vaza tráfego
        endpoint = "191.252.38.145:51820";
        persistentKeepalive = 25; # NAT/firewall da VPS não derrubar o túnel
      }
    ];
  };

  # Abertos para TODO mundo que chega ao servidor (LAN + túnel):
  #   80/443  -> CMS/Habbo web (o proxy da VPS e a LAN usam)
  #   2096    -> websocket do client Nitro (stream TCP na VPS + LAN)
  #   3000    -> jogo Habbo (aberto globalmente em network-local.nix por decisão)
  networking.firewall.allowedTCPPorts = [ 80 443 2096 ];

  # Resto dos serviços: SÓ LAN na NIC enp3s0 (ver network-local.nix e os módulos
  # forgejo.nix/observability.nix). A VPS (10.88.88.1) e a internet não alcançam
  # essas portas. Nota: extraInputRules é nftables e não funciona no backend
  # iptables atual, por isso a regra é por interface.
}