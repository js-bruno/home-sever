#!/usr/bin/env python3
"""Create Forgejo labels, milestones and issues from docs/tasks-implementacao.md.

Usage:
  export FORGEJO_URL=http://192.168.15.50:3001
  export FORGEJO_TOKEN=...           # scopes: write:repository, write:issue
  python3 scripts/forgejo_seed_tasks.py --dry-run
  python3 scripts/forgejo_seed_tasks.py --apply

The Forgejo 15.x API exposed by this instance does not include project-board
endpoints. This script creates the issues/labels/milestones; create the project
board itself in the Forgejo UI and add the issues to it. See
docs/forgejo-projects.md.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MD = ROOT / "docs" / "tasks-implementacao.md"
DEFAULT_URL = "http://192.168.15.50:3001"
DEFAULT_REPO = "homelab/nix-config"

TASK_RE = re.compile(
    r"^####\s+(F\d+\.\d+)\s+—\s+\[([^\]]+)\]\s+(MVP|Pós)\s+—\s+(.+?)\s*$",
    re.MULTILINE,
)
PHASE_RE = re.compile(r"^###\s+(F\d+)\s+—\s+(.+?)\s*$", re.MULTILINE)

PHASE_COLORS = {
    "F0": "2b8a3e",
    "F1": "2f9e44",
    "F2": "37b24d",
    "F3": "1c7ed6",
    "F4": "1971c2",
    "F5": "1864ab",
    "F6": "e67700",
    "F7": "d9480f",
    "F8": "868e96",
}
OWNER_COLORS = {"M": "e8590c", "A": "1971c2", "Auto": "6741d9"}
PRIORITY_COLORS = {"MVP": "2b8a3e", "Pós": "868e96"}

SPRINTS = [
    ("Sprint 1 — Fundação (F0–F2)", {"F0", "F1", "F2"}),
    ("Sprint 2 — Pipeline (F3–F5)", {"F3", "F4", "F5"}),
    ("Sprint 3 — Operação (F6–F7)", {"F6", "F7"}),
    ("Backlog — Pós-MVP", {"F8"}),
]


@dataclass
class Task:
    task_id: str
    owner: str
    priority: str
    title: str
    phase: str
    phase_title: str
    body: str

    @property
    def issue_title(self) -> str:
        return f"{self.task_id} — [{self.owner}] {self.priority} — {self.title}"

    @property
    def sprint(self) -> str:
        if self.priority == "Pós":
            return "Backlog — Pós-MVP"
        for name, phases in SPRINTS:
            if self.phase in phases:
                return name
        return SPRINTS[-1][0]

    @property
    def label_names(self) -> list[str]:
        return [
            f"fase/{self.phase}",
            f"owner/{self.owner}",
            f"prioridade/{self.priority}",
        ]

    def issue_body(self, md_rel: str) -> str:
        return f"""<!-- forgejo-seed-task: {self.task_id} -->
Fonte: `{md_rel}`

| Campo | Valor |
|---|---|
| Fase | {self.phase} — {self.phase_title} |
| Responsável | {self.owner} |
| Prioridade | {self.priority} |
| Sprint | {self.sprint} |

## Detalhes

{self.body}

---

Gerado automaticamente a partir de `{md_rel}`.
"""


def parse_tasks(md: str, md_rel: str) -> list[Task]:
    phase_matches = list(PHASE_RE.finditer(md))
    task_matches = list(TASK_RE.finditer(md))
    tasks: list[Task] = []

    for i, match in enumerate(task_matches):
        task_id, owner, priority, title = match.groups()
        body_start = match.end()
        body_end = task_matches[i + 1].start() if i + 1 < len(task_matches) else len(md)
        body = md[body_start:body_end]

        # Stop before the next phase heading / horizontal rule if the next
        # task heading did not catch it first.
        cut = re.search(r"(?m)^(?:###\s|##\s|---\s*$)", body)
        if cut:
            body = body[: cut.start()]
        body = body.strip()

        phase = task_id.split(".", 1)[0]
        phase_title = ""
        for pm in phase_matches:
            if pm.group(1) == phase and pm.start() < match.start():
                phase_title = pm.group(2).strip()
        if not phase_title:
            phase_title = phase

        tasks.append(
            Task(
                task_id=task_id,
                owner=owner,
                priority=priority,
                title=title.strip(),
                phase=phase,
                phase_title=phase_title,
                body=body,
            )
        )

    return tasks


class Forgejo:
    def __init__(self, base_url: str, token: str, repo: str):
        self.base_url = base_url.rstrip("/")
        self.token = token
        self.repo = repo

    def _url(self, path: str) -> str:
        return f"{self.base_url}/api/v1{path}"

    def api(self, method: str, path: str, data: dict[str, Any] | None = None) -> Any:
        payload = None
        headers = {
            "Accept": "application/json",
            "Authorization": f"token {self.token}",
        }
        if data is not None:
            payload = json.dumps(data).encode("utf-8")
            headers["Content-Type"] = "application/json"

        req = urllib.request.Request(
            self._url(path), data=payload, headers=headers, method=method
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                raw = response.read()
                if not raw:
                    return None
                return json.loads(raw.decode("utf-8"))
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", errors="replace")[:1000]
            raise RuntimeError(
                f"Forgejo API {exc.code} em {method} {path}: {detail}"
            ) from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(f"Não consegui falar com {self.base_url}: {exc}") from exc

    @property
    def repo_path(self) -> str:
        owner, repo = self.repo.split("/", 1)
        return f"/repos/{urllib.parse.quote(owner)}/{urllib.parse.quote(repo)}"

    def list_labels(self) -> list[dict[str, Any]]:
        return self.api("GET", f"{self.repo_path}/labels?limit=100") or []

    def create_label(self, name: str, color: str, description: str = "") -> dict[str, Any]:
        return self.api(
            "POST",
            f"{self.repo_path}/labels",
            {"name": name, "color": color, "description": description},
        )

    def list_milestones(self) -> list[dict[str, Any]]:
        return self.api("GET", f"{self.repo_path}/milestones?state=all&limit=100") or []

    def create_milestone(self, title: str, description: str = "") -> dict[str, Any]:
        return self.api(
            "POST",
            f"{self.repo_path}/milestones",
            {"title": title, "description": description},
        )

    def list_issues(self) -> list[dict[str, Any]]:
        return self.api(
            "GET", f"{self.repo_path}/issues?state=all&type=issues&limit=100"
        ) or []

    def create_issue(
        self,
        title: str,
        body: str,
        label_ids: list[int],
        milestone_id: int | None,
    ) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "title": title,
            "body": body,
            "labels": label_ids,
        }
        if milestone_id is not None:
            payload["milestone"] = milestone_id
        return self.api("POST", f"{self.repo_path}/issues", payload)


def planned_labels(tasks: list[Task]) -> list[tuple[str, str, str]]:
    labels: dict[str, tuple[str, str]] = {}
    for task in tasks:
        labels[f"fase/{task.phase}"] = (
            PHASE_COLORS.get(task.phase, "868e96"),
            f"Fase {task.phase}",
        )
        labels[f"owner/{task.owner}"] = (
            OWNER_COLORS.get(task.owner, "868e96"),
            f"Responsável: {task.owner}",
        )
        labels[f"prioridade/{task.priority}"] = (
            PRIORITY_COLORS.get(task.priority, "868e96"),
            f"Prioridade: {task.priority}",
        )
    return [(name, color, desc) for name, (color, desc) in sorted(labels.items())]


def ensure_labels(forgejo: Forgejo, tasks: list[Task]) -> dict[str, dict[str, Any]]:
    existing = {label["name"]: label for label in forgejo.list_labels()}
    result: dict[str, dict[str, Any]] = {}
    for name, color, description in planned_labels(tasks):
        if name in existing:
            result[name] = existing[name]
            print(f"label existente: {name}")
        else:
            created = forgejo.create_label(name, color, description)
            result[name] = created
            print(f"label criado: {name}")
    return result


def ensure_milestones(forgejo: Forgejo, tasks: list[Task]) -> dict[str, dict[str, Any]]:
    existing = {m["title"]: m for m in forgejo.list_milestones()}
    result: dict[str, dict[str, Any]] = {}
    used_sprints = {task.sprint for task in tasks}
    for title, phases in SPRINTS:
        if title not in used_sprints:
            continue
        if title in existing:
            result[title] = existing[title]
            print(f"milestone existente: {title}")
        else:
            description = f"Sprint do projeto Deploy LAN → VPS; fases: {', '.join(sorted(phases))}."
            created = forgejo.create_milestone(title, description)
            result[title] = created
            print(f"milestone criado: {title}")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--md", type=Path, default=DEFAULT_MD, help="Markdown source")
    parser.add_argument("--url", default=os.environ.get("FORGEJO_URL", DEFAULT_URL))
    parser.add_argument("--repo", default=os.environ.get("FORGEJO_REPO", DEFAULT_REPO))
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Cria labels/milestones/issues. Sem esta flag, só mostra o plano.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Mostra o plano sem chamar a API (padrão quando --apply não é usado).",
    )
    args = parser.parse_args()
    if args.apply and args.dry_run:
        parser.error("use --apply ou --dry-run, não os dois")

    if not args.md.exists():
        print(f"Markdown não encontrado: {args.md}", file=sys.stderr)
        return 1

    md = args.md.read_text(encoding="utf-8")
    try:
        md_rel = str(args.md.resolve().relative_to(ROOT))
    except ValueError:
        md_rel = str(args.md)

    tasks = parse_tasks(md, md_rel)
    if not tasks:
        print("Nenhuma task encontrada no Markdown.", file=sys.stderr)
        return 1

    print(f"Tasks encontradas: {len(tasks)}")
    print(f"Repo: {args.repo}")
    print(f"URL: {args.url}")
    print("\nLabels planejadas:")
    for name, color, _ in planned_labels(tasks):
        print(f"  - {name} (#{color})")
    print("\nMilestones/sprints planejados:")
    for title, phases in SPRINTS:
        count = sum(1 for t in tasks if t.sprint == title)
        if count:
            print(f"  - {title}: {count} tasks")
    print("\nTasks:")
    for task in tasks:
        print(f"  - {task.issue_title}  →  {task.sprint}")

    if not args.apply:
        print("\nDry-run: nenhuma chamada de escrita feita.")
        print("Para aplicar: defina FORGEJO_TOKEN e rode com --apply.")
        return 0

    token = os.environ.get("FORGEJO_TOKEN", "").strip()
    if not token:
        print("FORGEJO_TOKEN não definido; abortando --apply.", file=sys.stderr)
        return 1

    forgejo = Forgejo(args.url, token, args.repo)
    print("\n== Labels ==")
    labels = ensure_labels(forgejo, tasks)
    print("\n== Milestones ==")
    milestones = ensure_milestones(forgejo, tasks)

    print("\n== Issues ==")
    existing_issues = {issue["title"]: issue for issue in forgejo.list_issues()}
    created_count = 0
    skipped_count = 0
    for task in tasks:
        if task.issue_title in existing_issues:
            print(f"issue existente: {task.issue_title}")
            skipped_count += 1
            continue

        label_ids = [labels[name]["id"] for name in task.label_names]
        milestone = milestones.get(task.sprint)
        issue = forgejo.create_issue(
            title=task.issue_title,
            body=task.issue_body(md_rel),
            label_ids=label_ids,
            milestone_id=milestone["id"] if milestone else None,
        )
        print(f"issue criada: #{issue['number']} {task.issue_title}")
        created_count += 1

    print(f"\nResumo: {created_count} issues criadas, {skipped_count} já existiam.")
    print("\nPróximo passo: crie o Project board na UI do Forgejo.")
    print("Veja docs/forgejo-projects.md para as colunas e o processo de adicionar issues.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
