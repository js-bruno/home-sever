# Tasks detalhadas — Deploy automático LAN → VPS + monitoramento

> **Status:** planejado; nenhuma task executada.
> **Última atualização:** 2026-11-28
> **Fonte de verdade:** este arquivo. Os boards no ExcaliDash são a visão visual.
> **Runbook relacionado:** [agent-deploy.md](./agent-deploy.md)
> **Board resumido:** coleção `Projeto — Deploy LAN → VPS` (`f3a7486d-0449-4fea-bf0d-4ff3bd904155`) / desenho `Tasks — Deploy Automático e Monitoramento` (`ff69ec6e-273c-4c69-bb06-dbe6920ac9c2`).
> **Board detalhado:** desenho `Tasks — Detalhado (Passo a Passo)` (`a36ccac1-5d22-49bb-a7dc-a05b6cac026c`).
> **Forgejo Projects:** [forgejo-projects.md](./forgejo-projects.md) · seed: `scripts/forgejo_seed_tasks.py`.

## 1. Visão geral

O objetivo é fechar este ciclo:

```text
git push main
  → Forgejo Actions runner na LAN
  → nix build / testes
  → artefato imutável
  → deploy na VPS via WireGuard
  → healthcheck
  → monitoramento no Grafana
```

O projeto tem três trilhos:

1. **Controle — LAN (`shatterdome`)**: Forgejo, Actions runner, comin, builds Nix e observabilidade.
2. **Entrega — VPS Debian**: nginx/certbot, usuário `deploy`, releases imutáveis e runtime das apps.
3. **Observação — LAN + VPS**: Prometheus/Grafana/Loki na LAN; exporters na VPS via WireGuard.

### Decisão principal

- Apps **com estado** (Habbo, ExcaliDash, bancos) continuam na LAN; a VPS só faz proxy/TLS.
- Apps **novas e stateless** vão para a VPS.
- O **comin não roda na VPS**: ele atualiza o NixOS da LAN. O deploy da VPS é feito pelo Forgejo Actions.
- O runner de CI **não recebe sudo**. A VPS usa um usuário `deploy` restrito e, para apps dinâmicas, systemd user service.
- Nada de painel administrativo público. Deploy e monitoramento passam pelo WireGuard.

### MVP do fim de semana

Uma app piloto, deploy automático, rollback e monitoramento básico. Logs da VPS, segunda app e canary do comin podem ficar para depois.

## 2. Legenda

| Tag | Significado |
|---|---|
| **M** | Manual — só o usuário: UI, DNS, root/sudo, tokens, certificados, firewall, backups e decisões. |
| **A** | Assistido — o agente prepara/edita/valida; o usuário revisa e executa o que exige sudo/root. |
| **Auto** | Automático — CI, comin, systemd, certbot e alertas depois de configurados. |
| **MVP** | Prioridade neste fim de semana. |
| **Pós** | Próxima etapa; não bloqueia o MVP. |

## 3. Estado atual do projeto

Já existe:

- Forgejo na LAN, observabilidade com Prometheus/Grafana/Loki/Alloy e WireGuard com a VPS.
- ExcaliDash e Habbo públicos via proxy da VPS.
- Scripts de vhost público e documentação no repo.

Ainda falta para o fluxo completo:

- `ci-runner.nix` e `comin.nix` **não estão importados** em `services/default.nix`.
- `flake.nix` **não tem** o input `comin`.
- Forgejo ainda precisa de admin/org/repo/tokens conforme o runbook.
- Não existe usuário de deploy, releases, rollback nem workflow de deploy na VPS.
- A VPS não tem exporters nem scrape no Prometheus.
- O certificado de `draw.thisdev.space` ainda conflita com o de `hotel.thisdev.space`.
- O runbook `docs/agent-deploy.md` descreve o alvo, mas está à frente do repo atual.

## 4. Fluxo alvo

```text
┌──────────────────────────────┐    WG/SSH    ┌──────────────────────────────┐
│ LAN — shatterdome            │◄────────────►│ VPS — Debian                 │
│ Forgejo + Actions runner     │              │ nginx + certbot (80/443)     │
│ nix build / testes           │              │ usuário deploy (sem sudo)    │
│ comin (NixOS)                │              │ app estática ou user unit    │
│ Prometheus/Grafana/Loki      │              │ node_exporter + Alloy        │
└──────────────────────────────┘              └──────────────────────────────┘
```

## 5. Tasks

### F0 — Escopo e pré-requisitos

#### F0.1 — [M] MVP — Escolher a app piloto e o tipo

- **Objetivo:** escolher uma única app para validar o pipeline sem travar em runtime complexo.
- **Passos:**
  1. Listar as apps candidatas e marcar quais já têm build reproduzível ou flake.
  2. Preferir uma app **estática** ou um binário **Go/Rust** para o primeiro deploy.
  3. Evitar, neste fim de semana, apps com banco, migração ou runtime Node/PHP complexo.
  4. Registrar nome, repo/caminho, runtime, porta, health endpoint e se usa banco.
- **Aceite:** app piloto definida; caminho do repo e health endpoint conhecidos.
- **Depende de:** nada.

#### F0.2 — [M] MVP — Definir a política pública

- **Objetivo:** decidir o que pode ser exposto na VPS.
- **Passos:**
  1. Revisar a regra atual do repo: apenas ExcaliDash e Habbo públicos.
  2. Decidir se a app piloto será pública ou ficará LAN-only atrás do proxy.
  3. Se for pública, definir o domínio (`<app>.thisdev.space`) e a origem DNS.
  4. Atualizar a documentação e o desenho se a política mudar.
- **Aceite:** lista explícita do que é público e do que fica na LAN.
- **Depende de:** F0.1.

#### F0.3 — [A] MVP — Fechar arquitetura e critérios de aceite

- **Objetivo:** evitar mudar o desenho no meio da implementação.
- **Passos:**
  1. Confirmar VPS Debian, build na LAN e deploy por artefato.
  2. Confirmar que apps com estado ficam na LAN.
  3. Definir a estratégia de runtime: estático, binário + user service, Nix na VPS ou Podman rootless.
  4. Registrar os critérios de aceite do MVP.
- **Aceite:** decisão escrita neste arquivo; nenhuma dúvida de topologia.
- **Depende de:** F0.1 e F0.2.

#### F0.4 — [M] MVP — Confirmar pré-requisitos

- **Objetivo:** garantir que nenhuma fase vai travar por acesso.
- **Passos:**
  1. Confirmar acesso root/console à VPS.
  2. Confirmar admin do Forgejo e permissão para criar org/repo/tokens.
  3. Validar `wg show` nos dois lados e ping em `10.88.88.1`/`10.88.88.2`.
  4. Confirmar acesso ao DNS e que a porta 443 está livre.
  5. Confirmar a chave SSH que será usada pelo deploy.
- **Aceite:** todos os acessos testados; pendências registradas.
- **Depende de:** F0.3.

#### F0.5 — [M] MVP — Definir gatilho e alerta

- **Objetivo:** definir quando o deploy roda e como o operador é avisado.
- **Passos:**
  1. Escolher deploy automático na `main` ou apenas `workflow_dispatch`.
  2. Proteger a `main` e exigir CI verde.
  3. Escolher canal de alerta: Telegram, e-mail ou ambos.
  4. Testar o envio de uma mensagem antes de configurar os alertas reais.
- **Aceite:** gatilho, branch e canal de alerta definidos.
- **Depende de:** F0.1.

**Aceite da fase F0:** app piloto, política pública, arquitetura, acessos e alerta definidos.

---

### F1 — Baseline e backups

#### F1.1 — [M] MVP — Backup da VPS e da LAN

- **Objetivo:** ter um ponto de retorno antes de mexer em nginx, WireGuard e apps.
- **Passos:**
  1. Na VPS, copiar `/etc/nginx`, `/etc/letsencrypt`, `/etc/wireguard` e os arquivos de sistema relevantes.
  2. Fazer dump dos bancos existentes; se não houver, registrar “sem banco”.
  3. Na LAN, salvar a geração NixOS atual e o dump do Forgejo.
  4. Guardar os backups fora do host que será alterado.
- **Comandos de referência:**
  ```bash
  # Exemplo na VPS; ajuste os caminhos
  sudo tar -czf /root/backup-nginx-$(date +%F).tgz /etc/nginx /etc/letsencrypt
  sudo tar -czf /root/backup-wireguard-$(date +%F).tgz /etc/wireguard
  ```
- **Aceite:** backups identificáveis, com data e localização.
- **Depende de:** F0.4.

#### F1.2 — [A] MVP — Registrar baseline

- **Objetivo:** saber exatamente o estado antes das mudanças.
- **Passos:**
  1. Rodar `git status`, `git log --oneline -5` e `nix flake show`.
  2. Validar o build atual com `nix build .#nixosConfigurations.server.config.system.build.toplevel --no-link`.
  3. Registrar `systemctl --failed`, `wg show`, `nginx -T` e `certbot certificates`.
  4. Salvar a saída em um arquivo temporário fora do repo.
- **Aceite:** baseline registrado; build atual passando.
- **Depende de:** F1.1.

#### F1.3 — [M] MVP — Guardar informações de recuperação

- **Objetivo:** não perder acesso se uma chave ou certificado for substituído.
- **Passos:**
  1. Guardar host keys SSH, chaves WireGuard, certificados e senhas em local seguro.
  2. Confirmar que a chave privada do WireGuard não está no repositório.
  3. Testar que você consegue acessar a VPS e o servidor sem depender do que será alterado.
- **Aceite:** recuperação testada; segredos fora do Git.
- **Depende de:** F1.1.

#### F1.4 — [A] MVP — Congelar o escopo

- **Objetivo:** impedir que o fim de semana vire uma migração completa.
- **Passos:**
  1. Confirmar uma app piloto.
  2. Marcar migração de Habbo/ExcaliDash, NixOS na VPS e segunda app como “Pós”.
  3. Registrar que o comin é da LAN, não da VPS.
- **Aceite:** escopo escrito; mudanças fora dele vão para o backlog.
- **Depende de:** F0.3.

**Aceite da fase F1:** backups e baseline prontos; rollback points definidos.

---

### F2 — Rede, DNS e TLS

#### F2.1 — [M] MVP — Validar WireGuard e preparar firewall

- **Objetivo:** garantir que deploy e monitoramento passam pelo túnel, sem abrir portas administrativas.
- **Passos:**
  1. Rodar `wg show` na LAN e na VPS; confirmar handshake e IPs `10.88.88.2`/`10.88.88.1`.
  2. Testar `ping 10.88.88.1` na LAN e `ping 10.88.88.2` na VPS.
  3. Na VPS, permitir SSH apenas de `10.88.88.2` (ou do IP de administração) e exporters apenas no WG.
  4. Na LAN, liberar somente o necessário para deploy/monitoramento.
  5. Não abrir 3001, 3002, 9090, 9100, 3100 ou 12345 publicamente.
- **Aceite:** túnel ativo; portas administrativas fechadas.
- **Depende de:** F1.2.

#### F2.2 — [M] MVP — Criar DNS da app piloto

- **Objetivo:** permitir o certificado e o acesso público.
- **Passos:**
  1. Criar um registro **A** `<app>.thisdev.space` apontando para o IP da VPS.
  2. Aguardar a propagação.
  3. Validar com `dig +short <app>.thisdev.space`.
  4. Evitar wildcard se você usa HTTP-01; wildcard exige DNS-01.
- **Aceite:** domínio resolve para a VPS.
- **Depende de:** F0.2.

#### F2.3 — [M] MVP — Corrigir o certificado/vhost de `draw.thisdev.space`

- **Objetivo:** eliminar o conflito de certificado antes de adicionar novos vhosts.
- **Passos:**
  1. Na VPS, revisar `nginx -T` e localizar todos os `server_name` de `draw.thisdev.space`.
  2. Confirmar com `certbot certificates` qual certificado está associado.
  3. Garantir que o vhost de `draw` seja selecionado pelo `server_name`.
  4. Reemitir/ajustar o certificado com certbot e recarregar o nginx.
  5. Validar com `openssl s_client -connect draw.thisdev.space:443 -servername draw.thisdev.space`.
- **Aceite:** `draw.thisdev.space` apresenta o certificado correto.
- **Depende de:** F2.1.

#### F2.4 — [A] MVP — Preparar templates de nginx

- **Objetivo:** ter um padrão para cada tipo de app.
- **Passos:**
  1. Template para app estática: `root /srv/apps/<app>/current; try_files $uri $uri/ /index.html;`.
  2. Template para app dinâmica: `proxy_pass http://127.0.0.1:<porta>;` com headers `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`.
  3. Template para app que fica na LAN: `proxy_pass http://10.88.88.2:80;` com `Host` correto.
  4. Incluir `client_max_body_size`, timeouts e health endpoint.
- **Aceite:** templates revisados e testados com `nginx -t`.
- **Depende de:** F2.1.

#### F2.5 — [M] MVP — Aplicar e validar TLS

- **Objetivo:** confirmar que a app piloto responde em HTTPS.
- **Passos:**
  1. Criar o vhost em `/etc/nginx/sites-available/`.
  2. Ativar com symlink em `sites-enabled`.
  3. Rodar `nginx -t` e `systemctl reload nginx`.
  4. Emitir o certificado com certbot.
  5. Testar `curl -I https://<app>.thisdev.space`.
- **Aceite:** HTTPS 200/301 correto; certificado válido.
- **Depende de:** F2.2, F2.3 e F2.4.

**Aceite da fase F2:** WireGuard/firewall prontos; DNS resolve; TLS válido; nenhum painel público.

---

### F3 — Forgejo e CI/CD da LAN

#### F3.1 — [M] MVP — Configurar Forgejo

- **Objetivo:** ter o repositório e a organização que o runner vai usar.
- **Passos:**
  1. Criar o primeiro usuário do Forgejo; ele vira admin.
  2. Criar a organização `homelab`.
  3. Criar/migrar o repo `nix-config` e o repo da app.
  4. Fechar o registro (`DISABLE_REGISTRATION = true`) depois do admin.
  5. Ativar 2FA e proteger a branch `main`.
- **Aceite:** admin, org, repos e branch protection configurados.
- **Depende de:** F0.4.

#### F3.2 — [M] MVP — Criar tokens do runner e do comin

- **Objetivo:** permitir que runner e comin falem com o Forgejo sem segredo no repo.
- **Passos:**
  1. Criar o token de registro do runner na org `homelab`.
  2. Salvar em `/etc/forgejo-runner/token.env` com modo `0400`.
  3. Criar um token read-only do comin.
  4. Salvar em `/etc/comin/token` com modo `0400`.
  5. Nunca colar tokens no Git, no chat ou no desenho.
- **Aceite:** tokens existem e os serviços conseguem autenticar.
- **Depende de:** F3.1.

#### F3.3 — [A] MVP — Editar a configuração Nix

- **Objetivo:** ativar runner e comin no repo, e preparar o runner para deploy.
- **Passos:**
  1. Em `flake.nix`, adicionar o input `comin` e o módulo `comin.nixosModules.comin`.
  2. Em `hosts/server/services/default.nix`, importar `./ci-runner.nix` e `./comin.nix`.
  3. Em `ci-runner.nix`, adicionar `rsync` aos `hostPackages` e ajustar Node/build tools conforme a app.
  4. Revisar `comin.nix`: URL `http://127.0.0.1:3001/...`, branch `main`, token e healthcheck.
  5. Validar a avaliação do flake.
- **Arquivos:** `flake.nix`, `hosts/server/services/default.nix`, `hosts/server/services/ci-runner.nix`, `hosts/server/services/comin.nix`.
- **Aceite:** diff revisado; `nix flake show`/eval sem erro.
- **Depende de:** F3.2.

#### F3.4 — [M] MVP — Buildar e aplicar no servidor

- **Objetivo:** colocar runner/comin em execução com rollback disponível.
- **Passos:**
  1. Rodar `nix build .#nixosConfigurations.server.config.system.build.toplevel --no-link`.
  2. Anotar a geração atual: `readlink /nix/var/nix/profiles/system`.
  3. Aplicar com `sudo nixos-rebuild switch --flake .#server`.
  4. Se falhar, usar `sudo nixos-rebuild switch --rollback`.
- **Aceite:** switch concluído; serviços ativos.
- **Depende de:** F3.3.

#### F3.5 — [M] MVP — Verificar runner e comin

- **Objetivo:** confirmar que automação básica está de pé.
- **Passos:**
  1. `systemctl status forgejo gitea-runner-local comin`.
  2. Verificar o runner online na org do Forgejo.
  3. Rodar `comin status --oneline`.
  4. Acompanhar `journalctl -u comin -f` durante um commit de teste.
- **Aceite:** runner online; comin ativo; sem loop de falha.
- **Depende de:** F3.4.

#### F3.6 — [A] MVP — Ajustar o workflow de CI

- **Objetivo:** validar build e avaliação antes de qualquer deploy.
- **Passos:**
  1. Manter o job de eval em PR.
  2. Manter o build na `main`.
  3. Adicionar timeout, `--max-jobs 1` e cache quando possível.
  4. Testar um PR com erro proposital.
  5. Se `OFFLINE_MODE` bloquear `actions/checkout`, usar clone autenticado ou vendorizar a action.
- **Arquivo:** `.forgejo/workflows/ci.yml`.
- **Aceite:** CI falha em erro e passa no código bom.
- **Depende de:** F3.5.

#### F3.7 — [Auto] MVP — CI e comin em regime

- **Objetivo:** confirmar o fluxo automático da LAN.
- **Passos:**
  1. Fazer um commit trivial na `main`.
  2. Ver o CI rodar.
  3. Ver o comin buscar o commit e aplicar a config.
  4. Conferir o journal e o status.
- **Aceite:** commit na `main` chega ao servidor sem intervenção manual.
- **Depende de:** F3.6.

#### F3.8 — [A] Pós — Testar canary do comin

- **Objetivo:** testar mudança de config sem alterar o bootloader.
- **Passos:**
  1. Criar a branch `testing-server`.
  2. Fazer uma mudança trivial.
  3. Push e acompanhar `comin status`.
  4. Fazer merge na `main` só depois do teste.
- **Aceite:** branch de teste aplicada e reversível.
- **Depende de:** F3.7.

**Aceite da fase F3:** runner e comin ativos; CI eval/build confiável; nenhum sudo para o runner.

---

### F4 — Base da VPS

#### F4.1 — [M] MVP — Criar usuário de deploy

- **Objetivo:** ter um usuário restrito para receber artefatos, sem sudo.
- **Passos:**
  1. Criar `deploy` com shell válido e sem senha interativa.
  2. Criar o diretório `~deploy/.ssh` com modo `0700`.
  3. Gerar um par de chaves dedicado ao Forgejo Actions.
  4. Adicionar a chave pública em `authorized_keys` com `from="10.88.88.2"` e sem forwarding.
  5. Testar o login com a chave e confirmar que `sudo` não funciona.
- **Exemplo de restrição:**
  ```text
  from="10.88.88.2",no-agent-forwarding,no-port-forwarding,no-pty ssh-ed25519 AAAA... forgejo-actions
  ```
- **Aceite:** login por chave funciona; sudo negado.
- **Depende de:** F2.1.

#### F4.2 — [M] MVP — Preparar diretórios e runtime

- **Objetivo:** definir onde a release vive e como o nginx/serviço a lê.
- **Passos:**
  1. Criar `/srv/apps/<app>/releases` e `/srv/apps/<app>/shared`.
  2. Ajustar dono/grupo e permissões para `deploy:www-data`.
  3. Para app estática, o nginx lê `current/`.
  4. Para app dinâmica, criar systemd **user service** e habilitar linger.
  5. Configurar `EnvironmentFile` para segredos, modo `0600`.
- **Aceite:** diretórios existem; runtime escolhido; permissões corretas.
- **Depende de:** F0.3 e F4.1.

#### F4.3 — [M] MVP — Criar vhost e certificado

- **Objetivo:** publicar a app com TLS.
- **Passos:**
  1. Criar `/etc/nginx/sites-available/<app>.thisdev.space`.
  2. Apontar `root` para `current` ou proxy para a porta local.
  3. Ativar com symlink em `sites-enabled`.
  4. Rodar `nginx -t` e `systemctl reload nginx`.
  5. Emitir o certificado com certbot.
  6. Testar HTTPS e o health endpoint.
- **Aceite:** app responde em HTTPS; nginx sem erro.
- **Depende de:** F2.2 e F4.2.

#### F4.4 — [M] MVP — Firewall da VPS

- **Objetivo:** deixar somente o necessário exposto.
- **Passos:**
  1. Confirmar o firewall em uso (ufw/nftables); não instale dois.
  2. Permitir 22 apenas do WG/admin, 80/443 e 51820 públicos.
  3. Permitir 9100/9113 apenas de `10.88.88.2`.
  4. Bloquear todo o resto por padrão.
  5. Validar com `ss -tlnp` e um scan externo controlado.
- **Aceite:** portas administrativas fechadas; app e VPN funcionando.
- **Depende de:** F2.1 e F4.3.

#### F4.5 — [A] MVP — Preparar scripts de deploy e rollback

- **Objetivo:** ter uma ativação atômica, idempotente e reversível.
- **Passos:**
  1. `deploy.sh`: gerar release ID (timestamp + SHA), copiar artefato, criar symlink e rodar healthcheck.
  2. `rollback.sh`: apontar `current` para a release anterior e reiniciar o serviço se necessário.
  3. Usar `flock` para impedir deploy concorrente.
  4. Não colocar segredo no script; ler de variável de ambiente/arquivo.
  5. Limpar releases antigas mantendo as 3 últimas.
- **Arquivos:** `deploy/vps/deploy.sh`, `deploy/vps/rollback.sh`, `deploy/vps/nginx/`.
- **Aceite:** deploy e rollback revisados; nenhum sudo no runner.
- **Depende de:** F4.2.

#### F4.6 — [M] MVP — Testar com hello world

- **Objetivo:** validar a base antes de conectar a app real.
- **Passos:**
  1. Publicar um `index.html` ou `health.txt` de teste.
  2. Fazer o deploy manual.
  3. Validar `curl` no domínio.
  4. Alterar o arquivo, republicar e testar o rollback.
- **Aceite:** release, symlink e rollback funcionando.
- **Depende de:** F4.3 e F4.5.

**Aceite da fase F4:** VPS preparada; deploy user sem sudo; uma release manual e rollback funcionando.

---

### F5 — App piloto e pipeline de deploy

#### F5.1 — [M] MVP — Fornecer os dados da app

- **Objetivo:** eliminar dúvidas de build e runtime.
- **Passos:**
  1. Informar repo/caminho da app.
  2. Informar comando de build e saída (`result/`, binário, imagem).
  3. Informar porta e health endpoint.
  4. Informar se usa banco, migrations ou arquivos persistentes.
  5. Informar variáveis de ambiente necessárias, sem valores secretos.
- **Aceite:** ficha da app completa.
- **Depende de:** F0.1.

#### F5.2 — [A] MVP — Nixificar a app

- **Objetivo:** ter um build reproduzível na LAN.
- **Passos:**
  1. Criar/ajustar `flake.nix` e a derivation da app.
  2. Rodar `nix build .#<app> --max-jobs 1`.
  3. Confirmar que o resultado é determinístico e não contém segredo.
  4. Adicionar um health endpoint/arquivo de health.
  5. Documentar o output path.
- **Aceite:** `nix build` reproduzível; health definido.
- **Depende de:** F5.1.

#### F5.3 — [A] MVP — Implementar deploy

- **Objetivo:** copiar e ativar o artefato sem intervenção manual.
- **Passos:**
  1. Para estático: `rsync -az --delete result/ deploy@10.88.88.1:/srv/apps/<app>/releases/<rev>/`.
  2. Para binário: `scp` ou `nix copy` do closure.
  3. Criar o symlink `current` de forma atômica.
  4. Rodar healthcheck com retry.
  5. Em caso de falha, chamar `rollback.sh` e sair com erro.
  6. Para app dinâmica, usar `systemctl --user restart <app>`.
- **Aceite:** deploy manual e rollback testados.
- **Depende de:** F4.5 e F5.2.

#### F5.4 — [A] MVP — Criar o workflow de deploy

- **Objetivo:** disparar o deploy pelo Forgejo.
- **Passos:**
  1. Criar `.forgejo/workflows/deploy-vps.yml`.
  2. Começar com `workflow_dispatch`.
  3. Rodar em `runs-on: nixos`.
  4. Fazer checkout, `nix build`, e chamar `deploy/vps/deploy.sh`.
  5. Adicionar `timeout-minutes` e `concurrency` para não sobrepor deploys.
  6. Só habilitar push na `main` depois do teste manual.
- **Aceite:** workflow aparece no Forgejo; manual funciona.
- **Depende de:** F3.6 e F5.3.

#### F5.5 — [M] MVP — Configurar segredo do deploy

- **Objetivo:** autenticar na VPS sem colocar chave no repo.
- **Passos:**
  1. Criar o secret `VPS_DEPLOY_KEY` no Forgejo (org/repo).
  2. Criar o secret `VPS_KNOWN_HOSTS` com a host key de `10.88.88.1`.
  3. No workflow, escrever a chave em arquivo temporário com modo `0600`.
  4. Usar `ssh -i` e `StrictHostKeyChecking=yes`.
  5. Remover a chave temporária no final do job.
- **Aceite:** deploy autentica sem prompt; nenhum segredo em log.
- **Depende de:** F4.1 e F5.4.

#### F5.6 — [M] MVP — Primeiro deploy manual

- **Objetivo:** validar o caminho completo antes do automático.
- **Passos:**
  1. Disparar `workflow_dispatch`.
  2. Acompanhar o log do job.
  3. Verificar a release em `/srv/apps/<app>/releases/`.
  4. Confirmar o symlink `current` e o health.
  5. Validar HTTPS e o domínio.
- **Aceite:** app piloto no ar pelo pipeline.
- **Depende de:** F5.5.

#### F5.7 — [M] MVP — Ativar e testar o automático

- **Objetivo:** garantir que push na `main` deploya e que falha reverte.
- **Passos:**
  1. Habilitar o gatilho `push` na `main`.
  2. Fazer uma mudança trivial e observar o deploy.
  3. Simular falha de health ou artefato quebrado.
  4. Confirmar que o rollback voltou para a release anterior.
  5. Restaurar a versão boa.
- **Aceite:** auto deploy e rollback testados.
- **Depende de:** F5.6.

#### F5.8 — [Auto] MVP — Pipeline em regime

- **Objetivo:** operar sem intervenção em cada push.
- **Passos:**
  1. Push na `main` gera build.
  2. Deploy copia a release.
  3. Healthcheck aprova ou reverte.
  4. Notificação/log registra o resultado.
- **Aceite:** pipeline estável em dois deploys consecutivos.
- **Depende de:** F5.7.

**Aceite da fase F5:** deploy automático na `main`, rollback testado, segredos fora do repo.

---

### F6 — Monitoramento

#### F6.1 — [M] MVP — Instalar exporters na VPS

- **Objetivo:** ter métricas de host, nginx e app.
- **Passos:**
  1. Instalar `node_exporter`; escutar em `10.88.88.1:9100`.
  2. Ativar `stub_status` do nginx em `127.0.0.1:8080`.
  3. Instalar `nginx-prometheus-exporter`; escutar em `10.88.88.1:9113`.
  4. Instalar Alloy para logs (pode ficar para o Pós).
  5. Liberar no firewall apenas `10.88.88.2`.
- **Aceite:** `curl 10.88.88.1:9100/metrics` e `:9113/metrics` funcionam da LAN.
- **Depende de:** F2.1 e F4.4.

#### F6.2 — [A] MVP — Adicionar scrapes no Prometheus

- **Objetivo:** centralizar a coleta no Prometheus da LAN.
- **Passos:**
  1. Adicionar jobs `vps-node`, `vps-nginx` e `app`.
  2. Adicionar `blackbox_exporter` para os domínios públicos.
  3. Ajustar `scrape_interval` para 30s.
  4. Validar a config e recarregar o Prometheus.
  5. Conferir os targets na UI.
- **Arquivo:** `hosts/server/services/observability.nix`.
- **Aceite:** targets `UP`; app e VPS aparecem.
- **Depende de:** F6.1.

#### F6.3 — [A] MVP — Criar dashboard no Grafana

- **Objetivo:** ter uma visão única de operação.
- **Passos:**
  1. Adicionar painéis de CPU, RAM, disco e load da VPS.
  2. Adicionar painéis de requisições e 5xx do nginx.
  3. Adicionar `up` da app, latência e status HTTP.
  4. Adicionar validade do certificado.
  5. Adicionar anotação de deploy (versão/SHA).
- **Arquivo:** `hosts/server/services/grafana-dashboard.json` ou dashboard provisionado novo.
- **Aceite:** dashboard carrega sem erro e mostra dados reais.
- **Depende de:** F6.2.

#### F6.4 — [A] MVP — Criar alertas

- **Objetivo:** ser avisado antes de o usuário reclamar.
- **Passos:**
  1. App down por 2 minutos.
  2. 5xx acima do limite por 5 minutos.
  3. Disco acima de 80%.
  4. Certificado vencendo em 14 dias.
  5. Falha de deploy no CI.
- **Aceite:** regras salvas; teste manual dispara.
- **Depende de:** F6.3.

#### F6.5 — [M] MVP — Configurar contato e testar

- **Objetivo:** garantir que o alerta chega.
- **Passos:**
  1. Criar contato no Grafana (Telegram/e-mail).
  2. Enviar teste.
  3. Derrubar a app de propósito e confirmar o alerta.
  4. Restaurar e confirmar a resolução.
- **Aceite:** alerta recebido e resolvido.
- **Depende de:** F6.4.

#### F6.6 — [M] MVP — Monitor externo

- **Objetivo:** detectar queda mesmo se a LAN/internet cair.
- **Passos:**
  1. Criar um monitor HTTP em UptimeRobot/Healthchecks.
  2. Apontar para o domínio público.
  3. Configurar o contato de alerta.
  4. Testar.
- **Aceite:** monitor externo ativo.
- **Depende de:** F2.5.

#### F6.7 — [A] Pós — Logs da VPS no Loki

- **Objetivo:** centralizar logs sem expor Loki.
- **Passos:**
  1. Decidir entre túnel SSH persistente ou exceção controlada no WG.
  2. Configurar Alloy na VPS para journal e nginx.
  3. Adicionar labels `host`, `app` e `unit`.
  4. Testar consulta no Grafana.
- **Aceite:** logs aparecem no Loki; nada público.
- **Depende de:** F6.2.

#### F6.8 — [M] MVP — Validar exposição

- **Objetivo:** garantir que nada administrativo vazou.
- **Passos:**
  1. Rodar `ss -tlnp` na VPS.
  2. Fazer scan externo controlado.
  3. Confirmar que só 22/80/443/51820 respondem.
  4. Confirmar que exporters só respondem no WG.
- **Aceite:** nenhuma porta administrativa pública.
- **Depende de:** F4.4 e F6.1.

**Aceite da fase F6:** dashboard, alertas e monitor externo funcionando; nenhuma porta administrativa exposta.

---

### F7 — Segurança, backups e documentação

#### F7.1 — [M] MVP — Hardening da VPS e do Forgejo

- **Objetivo:** reduzir a superfície de ataque antes de considerar o projeto pronto.
- **Passos:**
  1. VPS: SSH key-only, sem root por senha, fail2ban e firewall revisado.
  2. Forgejo: registro fechado, 2FA, branch `main` protegida.
  3. Runner: somente repos confiáveis; sem sudo; sem segredo em PR.
  4. Revisar permissões de `/srv/apps` e dos arquivos de ambiente.
- **Aceite:** configurações revisadas; acessos desnecessários removidos.
- **Depende de:** F4.4 e F5.5.

#### F7.2 — [A] MVP — Segredos e rotação

- **Objetivo:** não depender de tokens manuais para sempre.
- **Passos:**
  1. Migrar tokens para sops ou secrets do Forgejo.
  2. Documentar onde cada segredo vive.
  3. Criar procedimento de rotação.
  4. Rodar `git grep` para confirmar que não há segredo no repo.
- **Aceite:** segredos fora do Git; rotação documentada.
- **Depende de:** F3.2 e F5.5.

#### F7.3 — [M] MVP — Backup e restauração

- **Objetivo:** garantir que uma falha de app ou VPS é recuperável.
- **Passos:**
  1. Backup de `/srv/apps`, `/etc/nginx`, `/etc/letsencrypt` e banco.
  2. Backup do Forgejo e da config NixOS.
  3. Testar restauração de uma release.
  4. Definir retenção e local offsite.
- **Aceite:** restore de uma release testado.
- **Depende de:** F1.1 e F5.7.

#### F7.4 — [A] MVP — Documentar o runbook

- **Objetivo:** permitir operar sem depender da conversa.
- **Passos:**
  1. Criar `docs/vps-deploy.md`.
  2. Documentar deploy, rollback, adicionar app, rotação e troubleshooting.
  3. Documentar o que é público e o que é LAN-only.
  4. Atualizar `AGENTS.md` com o estado final.
- **Aceite:** runbook revisado; comandos testados.
- **Depende de:** F5.8 e F6.5.

#### F7.5 — [M] MVP — Aceite final

- **Objetivo:** confirmar o MVP antes de congelar.
- **Passos:**
  1. Rodar o checklist de aceite final.
  2. Fazer um deploy de teste e um rollback.
  3. Confirmar dashboard e alerta.
  4. Confirmar que nenhum segredo está no repo.
- **Aceite:** checklist completo; projeto liberado para uso.
- **Depende de:** todas as fases MVP.

**Aceite da fase F7:** operação documentada; backup restaurável; checklist completo.

---

### F8 — Pós-MVP

#### F8.1 — [A] Pós — Template de onboarding

- **Objetivo:** repetir o processo sem redescobrir cada passo.
- **Passos:**
  1. Criar um checklist de nova app.
  2. Incluir build, health, vhost, deploy, dashboard e alerta.
  3. Testar com a segunda app.
- **Aceite:** template usado em uma app real.

#### F8.2 — [A] Pós — Runtime de apps dinâmicas

- **Objetivo:** definir o padrão para apps que não são estáticas.
- **Passos:**
  1. Comparar Nix na VPS, systemd user service e Podman rootless/OCI.
  2. Escolher o padrão e documentar.
  3. Testar com uma app Node/PHP/Python.
- **Aceite:** decisão registrada e testada.

#### F8.3 — [M] Pós — Segunda app

- **Objetivo:** validar que o processo é repetível.
- **Passos:**
  1. Escolher uma segunda app.
  2. Repetir F5 e F6.
  3. Ajustar o template.
- **Aceite:** segunda app no ar pelo pipeline.

#### F8.4 — [A] Pós — Atualizar o desenho

- **Objetivo:** manter a arquitetura visual fiel ao ambiente real.
- **Passos:**
  1. Atualizar o board no ExcaliDash via MCP.
  2. Incluir VPS, deploy, monitoramento e domínios reais.
  3. Remover setas duplicadas e anotações obsoletas.
- **Aceite:** desenho bate com o runbook.

#### F8.5 — [M] Pós — Migração de apps com estado

- **Objetivo:** avaliar se Habbo/ExcaliDash devem sair da LAN.
- **Passos:**
  1. Avaliar banco, storage, backup, latência e custo.
  2. Fazer plano separado; não misturar com este MVP.
  3. Só migrar depois de o pipeline estar estável.
- **Aceite:** decisão documentada; nenhuma migração impulsiva.

---

## 6. Ordem recomendada

1. **Sexta:** F0, F1 e F2.
2. **Sábado manhã:** F3.
3. **Sábado tarde:** F4 e F5.
4. **Sábado noite:** F6.
5. **Domingo:** F7 e, se sobrar, F8.

**Corte de escopo se atrasar:** mantenha deploy + rollback + métricas + alerta. Deixe logs da VPS, canary do comin, segunda app e atualização do desenho para depois.

## 7. Fora de escopo neste fim de semana

- Converter a VPS para NixOS.
- Migrar Habbo/ExcaliDash ou bancos com estado.
- Dar sudo ao runner de CI.
- Expor Forgejo, Grafana, Prometheus, Loki ou exporters publicamente.
- Auto-migrar banco sem backup/rollback.
- Tentar todas as apps de uma vez.

## 8. Decisões pendentes

- [ ] Qual é a app piloto e o tipo dela?
- [ ] A app usa banco? Onde ele fica?
- [ ] A VPS continua Debian? Para apps dinâmicas, Nix na VPS ou Podman rootless?
- [ ] Deploy automático na `main` ou aprovação manual?
- [ ] Canal de alerta: Telegram, e-mail ou ambos?

## 9. Arquivos previstos

| Arquivo | Ação |
|---|---|
| `flake.nix` | input/módulo do comin |
| `hosts/server/services/default.nix` | importar `ci-runner.nix` e `comin.nix` |
| `hosts/server/services/ci-runner.nix` | adicionar `rsync`/pacotes de build |
| `hosts/server/services/observability.nix` | scrapes da VPS, blackbox e logs |
| `hosts/server/wireguard-vps.nix` | regras de deploy/monitoramento |
| `.forgejo/workflows/deploy-vps.yml` | workflow de deploy |
| `deploy/vps/` | `deploy.sh`, `rollback.sh`, templates nginx |
| `docs/vps-deploy.md` | runbook operacional |
| `/srv/apps/` na VPS | releases, `current` e `shared` |

## 10. Checklist de aceite final

- [ ] `git push main` → CI builda → VPS recebe release → health 200.
- [ ] Rollback para a release anterior funciona.
- [ ] Grafana mostra VPS, app, nginx e certificado.
- [ ] Alerta de app down dispara e chega no canal escolhido.
- [ ] Externo só vê 22/80/443/51820.
- [ ] Nenhum segredo no repo; runner sem sudo; deploy user restrito.
- [ ] Backup restaurável; runbook atualizado.
