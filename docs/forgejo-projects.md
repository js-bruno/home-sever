# Forgejo Projects — tasks, labels, milestones e board

Este documento explica como carregar as tasks de
[`tasks-implementacao.md`](./tasks-implementacao.md) no Forgejo e montar o
Kanban/sprints usando **Forgejo Projects**.

## Por que o script existe

O Forgejo 15.0.6 expõe labels, milestones e issues na API, mas **não expõe
endpoints para criar o Project board**. A API pública do instance não tem
rotas de projects (verificado no swagger). Portanto:

- o script cria **labels**, **milestones** e **issues**;
- o **Project board** é criado na UI do Forgejo e recebe as issues;
- não mexemos no SQLite do Forgejo para criar o board.

O script é idempotente: labels existentes são reaproveitadas, milestones
existentes são reaproveitados e issues com o mesmo título são puladas.

## Pré-requisitos

- Forgejo ativo em `http://192.168.15.50:3001`.
- Admin/org `homelab` e repo `nix-config` já criados.
- Um token com escopos:
  - `write:repository` (labels e milestones);
  - `write:issue` (issues).
- Python 3 na máquina de onde o script será executado.

O token é pessoal e não deve ser commitado. O script lê `FORGEJO_TOKEN` do
ambiente.

## 1. Criar o token

No Forgejo:

1. Avatar → **Settings** → **Applications**.
2. **Generate New Token**.
3. Nome: `seed-tasks-local`.
4. Escopos: `write:repository` e `write:issue`.
5. Copie o token uma única vez.

## 2. Rodar o dry-run

Na raiz do repo:

```bash
export FORGEJO_URL="http://192.168.15.50:3001"
export FORGEJO_REPO="homelab/nix-config"
python3 scripts/forgejo_seed_tasks.py --dry-run
```

O dry-run não chama a API. Ele mostra:

- quantidade de tasks encontradas;
- labels que serão criadas;
- milestones/sprints;
- títulos das issues.

## 3. Aplicar labels, milestones e issues

```bash
read -r -s -p "Forgejo token: " FORGEJO_TOKEN
export FORGEJO_TOKEN
echo

python3 scripts/forgejo_seed_tasks.py --apply

unset FORGEJO_TOKEN
```

O script cria:

- **labels de fase:** `fase/F0` … `fase/F8`;
- **labels de dono:** `owner/M`, `owner/A`, `owner/Auto`;
- **labels de prioridade:** `prioridade/MVP`, `prioridade/Pós`;
- **milestones:**
  - `Sprint 1 — Fundação (F0–F2)`
  - `Sprint 2 — Pipeline (F3–F5)`
  - `Sprint 3 — Operação (F6–F7)`
  - `Backlog — Pós-MVP (F8)`
- **uma issue por task** (`F0.1` … `F8.5`), com o corpo detalhado do Markdown.

Se algo já existir, o script apenas informa e segue.

## 4. Criar o Project board na UI

No repo `homelab/nix-config`:

1. Abra a aba **Projects**.
2. **New Project**.
3. Título: `Deploy LAN → VPS`.
4. Descrição: `Tasks de docs/tasks-implementacao.md; sprints por milestone.`
5. Crie as colunas:
   - `Backlog`
   - `A fazer`
   - `Em andamento`
   - `Bloqueado`
   - `Concluído`
6. Use **Add issues** para adicionar as issues ao projeto:
   - filtre por milestone `Sprint 1 — Fundação (F0–F2)` e adicione as tarefas;
   - repita para `Sprint 2`, `Sprint 3` e `Backlog`;
   - ou filtre por label `prioridade/MVP` para adicionar o escopo do fim de semana.

O board é o Kanban. As colunas representam o estado; as labels representam
fase, dono e prioridade; os milestones representam os sprints.

## 5. Usar no dia a dia

- **Kanban:** mova os cards entre `A fazer`, `Em andamento`, `Bloqueado` e
  `Concluído`.
- **Sprint:** filtre pelo milestone do sprint atual.
- **Responsável:** use as labels `owner/M`, `owner/A` e `owner/Auto`.
- **Prioridade:** use `prioridade/MVP` e `prioridade/Pós`.
- **Fase:** use `fase/F0` … `fase/F8`.
- **Detalhes:** o corpo da issue tem objetivo, passos, arquivos e critério de
  aceite.

## 6. Reexecutar depois de editar o Markdown

O script pula issues existentes; ele não atualiza o corpo automaticamente.
Depois de mudar o Markdown:

1. edite a issue correspondente na UI; ou
2. apague a issue e rode `--apply` novamente; ou
3. evoluia o script com um modo `--update` (próximo passo).

## 7. Segurança

- Não coloque `FORGEJO_TOKEN` no Git, no shell history ou no ExcaliDash.
- Use o menor escopo possível.
- Revogue o token depois da carga inicial, se não for reutilizá-lo.
- O Project board não precisa de token adicional: é operado pela UI.
- Não crie board via SQLite; isso quebra o modelo do Forgejo e não é suportado.

## 8. Limitações

- Forgejo Projects não tem burndown/velocity nativos.
- Para Scrum completo com métricas, seria necessário Plane/Taiga/OpenProject,
  que são mais pesados e não são o foco deste setup.
- A API de projects pode aparecer em versões futuras; se aparecer, o script
  pode ser estendido para criar o board automaticamente.
