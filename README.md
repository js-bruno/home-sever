```
        ▗▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▖
        ▐██████████████████████████████████████████████████████████████▌
        ▐███▛▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▜███▌
        ▐███   ▟█▙   ▟█▙                                     ▟█▙   ███▌
        ▐███  ▟███▙ ▟███▙   ▗█▖                       ▗█▖   ▟███▙  ███▌
        ▐███  ▜███▛ ▜███▛  ▟███▙   gipsydanger       ▟███▙  ▜███▛  ███▌
        ▐███   ▜█▛   ▜█▛  ▟█████▙  @shatterdome     ▟█████▙  ▜█▛   ███▌
        ▐███              ▜█████▛                     ▜█████▛        ███▌
        ▐██████████████████████████████████████████████████████████████▌
        ▝▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▘

                gipsydanger@shatterdome
                ────────────────────────────────────────────────────────
  OS            NixOS 26.05 (Yarara) x86_64          Host          shatterdome
  Kernel        Linux 6.18.44                        Shell         zsh 5.3
  Bootloader    systemd-boot (EFI)                   Terminal      hermes (tui)
  CPU           Intel Pentium G620 (2) @ 2.60 GHz    GPU           Intel HD 2000 (Sandy Bridge)
  Memory        7.64 GiB (2.6 GiB em uso)            Swap          8.80 GiB
  Disk (/dev/sda2) 136 GiB ext4 · 44 GiB usados     Disk (/dev/sdb) 465 GiB NTFS (untouched)
  Packages      1766 system · 938 user               Locale        pt_BR.UTF-8
  IP (enp3s0)   192.168.15.50/24                    TZ            America/Fortaleza
  LAN DNS       192.168.15.50 (dnsmasq)             WireGuard     10.88.88.2/24 → VPS
  Desktop       MATE + LightDM (multi-user on boot) Nix           flakes, nix-command
```

Servidor doméstico comprado por 200 reais na OLX: NixOS declarativo em flake
único com home-manager — 2 vCPU / 8 GB servindo hotel Habbo, Git self-hosted,
documentos, desenho colaborativo e dashboard de métricas.

## Serviços

### LAN — `192.168.15.0/24` (nomes resolvidos pelo dnsmasq)

| Serviço | URL |
|---|---|
| Forgejo (Git, Actions) | http://192.168.15.50:3001 |
| ExcaliDash (Excalidraw colaborativo) | http://meuexcalidraw.com |
| Paperless-ngx (documentos + OCR) | http://meupaperless.com |
| Glance (dashboard) | http://meuglance.com |
| Netdata (métricas ao vivo) | http://meunetdata.com |
| Grafana | http://192.168.15.50:3002 |
| Hotel Habbo | http://caravelho.com.br |
| MariaDB | `3306` |
| SSH | `2222` |
| Minecraft | `25565` (desligado) |

### Público — via VPS `191.252.38.145` + WireGuard

| Serviço | URL | Estado |
|---|---|---|
| Hotel Habbo | https://hotel.thisdev.space | ✅ cert válido + wss 2096 |
| ExcaliDash | https://draw.thisdev.space | ⚠️ vhost/cert pendente (cai no cert do hotel) |

## Aplicando

```bash
nix build .#nixosConfigurations.server.config.system.build.toplevel --no-link
sudo nixos-rebuild switch --flake .#server
```

O `/etc/nixos` está **stale** — a fonte de verdade é este repo, branch `main`.

## Pendências

1. Vhost + certificado de `draw.thisdev.space` na VPS:
   `bash setup-vps-public-vhost.sh thisdev.space draw`.
2. `sops.nix`, `comin.nix`, `ci-runner.nix` e `net-fallback.nix` existem em
   `services/` mas não estão importados — não sobem. `alloy.service` mascarado:
   logs não chegam ao Loki.
3. Migrar os segredos manuais (`/etc/`) para sops-nix.

