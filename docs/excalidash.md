# ExcaliDash Nix-native + MCP

Serviço de Excalidraw com persistência, contas e colaboração, rodando **sem
Docker/Podman**: backend Node/Prisma como serviço systemd, frontend estático no
nginx e um servidor MCP em Python/FastMCP.

- URL pública: `https://draw.thisdev.space/`
- URL LAN: `http://meuexcalidraw.com/`
- API REST/Socket.IO: mesma origem, em `/api/` e `/socket.io/`
- MCP: `https://draw.thisdev.space/api/mcp` (ou LAN)
- Dados: `/var/lib/excalidash` e `/nix/store` (código)

> O ExcaliDash não tem plugins de UI. Este serviço entrega a API/MCP para
> automação externa; não há botão de instalar plugins no editor.

## Arquitetura

```text
Internet
  └─ https://draw.thisdev.space
      └─ nginx da VPS (TLS/certbot)
          └─ WireGuard → nginx do shatterdome
              ├─ /*        → dist do frontend
              ├─ /api/     → 127.0.0.1:8000 (Node/Prisma)
              ├─ /socket.io/ → 127.0.0.1:8000
              └─ /api/mcp  → 127.0.0.1:8096 (MCP)
```

O backend e o MCP escutam só em loopback. O vhost `draw` do shatterdome aceita
somente a VPS (`10.88.88.1`) e a LAN; o vhost LAN aceita somente a LAN.

O antigo Excalidraw em Podman é removido do systemd junto com este módulo.
Os desenhos antigos ficavam no `localStorage` de `http://meuexcalidraw.com`;
exporte `.excalidraw` antes do switch se quiser preservá-los. A imagem/dados
antigos em `/var/lib/containers` podem ser limpos depois, se não houver outro
container em uso.

## Arquivos

| Arquivo | Função |
|---|---|
| `hosts/server/services/excalidash/default.nix` | módulo NixOS, serviços e vhosts |
| `hosts/server/services/excalidash/packages.nix` | frontend/backend/Prisma/MCP |
| `hosts/server/services/excalidash/mcp_server.py` | ferramentas MCP |
| `hosts/server/setup-vps-public-vhost.sh` | vhost + cert na VPS |
| `hosts/server/fix-vps-vhost-cert.sh` | repara vhost/TLS já existente na VPS |
| `hosts/server/services/default.nix` | importa `./excalidash` |

## Primeiro deploy

1. Validar/buildar no servidor:
   ```bash
   cd ~/.config/nix-config
   nix build .#nixosConfigurations.server.config.system.build.toplevel --no-link
   ```
2. Aplicar (o agente não roda sudo):
   ```bash
   sudo nixos-rebuild switch --flake .#server
   ```
3. Verificar:
   ```bash
   systemctl status excalidash-secrets excalidash-backend excalidash-mcp
   curl -fsS http://127.0.0.1:8000/health
   curl -fsS http://127.0.0.1:8096/health
   ```
4. Criar o administrador na LAN:
   ```text
   http://meuexcalidraw.com
   ```
   O código de bootstrap aparece no journal:
   ```bash
   sudo journalctl -u excalidash-backend -n 300 --no-pager | grep -i bootstrap
   ```
   Use o código, crie a conta e mantenha o auto-registro desligado.
5. Publicar na VPS (uma vez):
   ```bash
   scp hosts/server/setup-vps-public-vhost.sh root@191.252.38.145:/tmp/
   ssh root@191.252.38.145 'bash /tmp/setup-vps-public-vhost.sh thisdev.space draw'
   ```
   O DNS `draw.thisdev.space` já deve apontar para a VPS.

## Configurar o MCP

O MCP precisa de duas credenciais diferentes:

1. **API key do ExcaliDash** (servidor → ExcaliDash):
   - entre como admin em `https://draw.thisdev.space`;
   - abra as configurações de API keys e crie uma chave (escopos de desenhos e
     coleções);
   - adicione ao arquivo de ambiente:
     ```bash
     sudo sh -c 'printf "\nEXCALIDASH_API_KEY=exd_...\n" >> /var/lib/excalidash/env'
     sudo systemctl restart excalidash-mcp
     ```
   - a chave não é enviada aos clientes MCP.

2. **Token MCP** (cliente → MCP):
   ```bash
   sudo grep '^MCP_AUTH_TOKEN=' /var/lib/excalidash/env
   ```
   O cliente deve enviar `Authorization: Bearer <token>`.

Configuração típica de cliente MCP:

```json
{
  "mcpServers": {
    "excalidash": {
      "type": "streamable-http",
      "url": "https://draw.thisdev.space/api/mcp",
      "headers": {
        "Authorization": "Bearer SEU_MCP_AUTH_TOKEN"
      }
    }
  }
}
```

> Enquanto o certificado público da VPS não estiver emitido (o vhost `draw`
> pode estar servindo o certificado de `hotel.thisdev.space`), use a URL da LAN:
> `http://meuexcalidraw.com/api/mcp`. Depois de rodar
> `setup-vps-public-vhost.sh thisdev.space draw`, troque para a URL pública.

### OpenCode

No `~/.config/opencode/opencode.jsonc` (mantenha o arquivo com permissão
`600`, pois contém o token):

```jsonc
{
  "mcp": {
    "servers": {
      "excalidash": {
        "type": "remote",
        "url": "http://meuexcalidraw.com/api/mcp",
        "oauth": false,
        "headers": {
          "Authorization": "Bearer SEU_MCP_AUTH_TOKEN"
        }
      }
    }
  }
}
```

`oauth: false` é obrigatório: o servidor usa Bearer token estático, não OAuth.
Se o OpenCode já estava aberto, reinicie-o ou adicione o servidor em runtime
pelo endpoint `PUT /api/experimental/mcp/excalidash`; `opencode mcp list` pode
não refletir configs globais em algumas versões, mas `/mcps` e
`GET /api/mcp` mostram o estado real.

Ferramentas disponíveis:

| Ferramenta | Uso |
|---|---|
| `list_drawings` | lista/busca desenhos |
| `get_drawing` | lê a cena Excalidraw |
| `create_drawing` | cria desenho |
| `update_drawing` | atualiza nome/cena/appState |
| `append_elements` | anexa elementos completos |
| `add_text` | atalho para inserir texto |
| `list_collections` | lista coleções |
| `create_collection` | cria coleção |

O MCP autentica no ExcaliDash com API key; não usa CSRF e não depende de
cookies. Para testar sem cliente MCP, use `curl` no endpoint com o token MCP.

## Atualizar o ExcaliDash

O pacote está pinado em `v0.7.0` e nas engines do Prisma 5.22.0. Para atualizar:

1. Suba `version`, `rev` e o hash do source em `packages.nix`.
2. Recalcule os `npmDepsHash` de `backend` e `frontend` (`nix build` com
   `lib.fakeHash` mostra o hash correto).
3. Se o Prisma mudar, atualize a versão/commit e os hashes das engines.
4. Rode `nix build ...` e os testes de migração/health antes do switch.

O frontend e o backend precisam ficar na mesma versão.

## Backup e restore

- O SQLite, uploads e backups ficam em `/var/lib/excalidash`.
- O backend agenda backup diário às 04:00 (`BACKUP_SCHEDULE`) em
  `/var/lib/excalidash/backups`, retenção de 14 dias.
- Exportação por conta: **Settings → Export backup** (`.excalidash`).
- Para copiar o banco/backups para fora:
  ```bash
  sudo tar -C /var/lib/excalidash -czf /tmp/excalidash-$(date +%F).tgz data uploads backups env
  ```
  Guarde o `env` separado: ele contém `JWT_SECRET`, `CSRF_SECRET`,
  `API_KEY_HASH_PEPPER`, `MCP_AUTH_TOKEN` e `EXCALIDASH_API_KEY`.

## Troubleshooting

| Sintoma | Verificar |
|---|---|
| Backend não sobe | `journalctl -u excalidash-backend`; `EnvironmentFile`; permissões de `/var/lib/excalidash` |
| `Missing required environment variable: JWT_SECRET` | `excalidash-secrets` não rodou ou o env está vazio |
| Nginx 502 | `curl http://127.0.0.1:8000/health`; unit backend |
| Login redireciona errado | `FRONTEND_URL`, `TRUST_PROXY`, headers `X-Forwarded-*` |
| WebSocket não conecta | `location /socket.io/` e upgrade; `TRUST_PROXY` |
| MCP 401 | header `Authorization: Bearer <MCP_AUTH_TOKEN>` |
| MCP 500/erro de API | `EXCALIDASH_API_KEY` ausente/inválida; restart do MCP |
| HTTPS com `CN=hotel.thisdev.space` em `draw` | `bash hosts/server/fix-vps-vhost-cert.sh thisdev.space draw` na VPS (verifica vhost, emite cert, força redirect) |
| `opencode mcp list` vazio, mas `/mcps` conectado | use `/mcps`/`GET /api/mcp`; reinicie o OpenCode se necessário |
| Prisma warning de OpenSSL 1.1 | aviso cosmético; o SQLite e o client funcionam |
| Node 24 crash no servidor | CPU G620 não roda o Node 24 do nixpkgs; o pacote usa Node 26 |
| Upload 413 | `client_max_body_size` 50m nos dois nginx e limites do backend |
| Desenhos antigos não aparecem | o app oficial antigo usava `localStorage`; exporte `.excalidraw` antes |

## Rollback

```bash
sudo nixos-rebuild switch --rollback
```

Na VPS, remova o vhost `draw.thisdev.space` se necessário. O volume de dados
em `/var/lib/excalidash` não é removido pelo rollback.
