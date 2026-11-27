#!/usr/bin/env python3
"""MCP server for ExcaliDash.

Expõe a REST API do ExcaliDash como ferramentas MCP. O servidor roda em
127.0.0.1 e é publicado pelo nginx em /api/mcp.

Autenticação:
  - clientes MCP: Authorization: Bearer $MCP_AUTH_TOKEN
  - servidor -> ExcaliDash: Bearer $EXCALIDASH_API_KEY

O API key é criado na UI do ExcaliDash (Settings -> API keys) e colocado no
arquivo /var/lib/excalidash/env.
"""

from __future__ import annotations

import hmac
import os
import random
import time
import uuid
from typing import Any

import httpx
import uvicorn
from mcp.server.fastmcp import FastMCP
from mcp.server.transport_security import TransportSecuritySettings
from starlette.responses import JSONResponse

API_URL = os.environ.get("EXCALIDASH_API_URL", "http://127.0.0.1:8000").rstrip("/")
MCP_PORT = int(os.environ.get("MCP_PORT", "8096"))
MCP_AUTH_TOKEN = os.environ.get("MCP_AUTH_TOKEN", "").strip()
API_KEY = os.environ.get("EXCALIDASH_API_KEY", "").strip()

mcp = FastMCP(
    name="ExcaliDash",
    instructions=(
        "Ferramentas para listar, ler, criar e editar desenhos Excalidraw "
        "hospedados no ExcaliDash. Prefira get_drawing antes de editar e "
        "use append_elements/add_text para alterações incrementais."
    ),
    host="127.0.0.1",
    port=MCP_PORT,
    streamable_http_path="/api/mcp",
    stateless_http=True,
    json_response=True,
    # O servidor escuta só em loopback e exige Bearer token; o Host chega
    # reescrito pelo nginx. A proteção de DNS rebinding do FastMCP bloquearia
    # clientes web legítimos por causa do Origin público.
    transport_security=TransportSecuritySettings(
        enable_dns_rebinding_protection=False,
    ),
)


def _api_key() -> str:
    if not API_KEY:
        raise RuntimeError(
            "EXCALIDASH_API_KEY não configurado. Crie uma API key em "
            "Settings -> API keys no ExcaliDash e adicione ao arquivo "
            "/var/lib/excalidash/env."
        )
    return API_KEY


async def _api(method: str, path: str, **kwargs: Any) -> Any:
    headers = {"Authorization": f"Bearer {_api_key()}"}
    timeout = httpx.Timeout(60.0, connect=10.0)
    async with httpx.AsyncClient(base_url=API_URL, headers=headers, timeout=timeout) as client:
        response = await client.request(method, path, **kwargs)
    if response.status_code >= 400:
        detail = response.text[:1000]
        raise RuntimeError(f"ExcaliDash API {response.status_code}: {detail}")
    if not response.content:
        return None
    return response.json()


def _text_element(
    text: str,
    x: float,
    y: float,
    font_size: int = 20,
    color: str = "#1e1e1e",
) -> dict[str, Any]:
    lines = text.splitlines() or [""]
    width = max(80.0, max(len(line) for line in lines) * font_size * 0.62)
    height = max(font_size * 1.25, len(lines) * font_size * 1.25)
    now = int(time.time() * 1000)
    nonce = random.randint(1, 2**31 - 1)

    return {
        "id": uuid.uuid4().hex,
        "type": "text",
        "x": x,
        "y": y,
        "width": width,
        "height": height,
        "angle": 0,
        "strokeColor": color,
        "backgroundColor": "transparent",
        "fillStyle": "solid",
        "strokeWidth": 2,
        "strokeStyle": "solid",
        "roughness": 1,
        "opacity": 100,
        "groupIds": [],
        "frameId": None,
        "roundness": None,
        "seed": nonce,
        "version": 1,
        "versionNonce": nonce,
        "isDeleted": False,
        "boundElements": None,
        "updated": now,
        "link": None,
        "locked": False,
        "text": text,
        "fontSize": font_size,
        "fontFamily": 1,
        "textAlign": "left",
        "verticalAlign": "top",
        "containerId": None,
        "originalText": text,
        "lineHeight": 1.25,
        "baseline": font_size,
    }


@mcp.tool()
async def list_drawings(
    search: str | None = None,
    collection_id: str | None = None,
    limit: int = 50,
    offset: int = 0,
) -> dict[str, Any]:
    """Lista desenhos do workspace, com busca opcional por nome."""
    params: dict[str, str] = {
        "limit": str(max(1, min(limit, 200))),
        "offset": str(max(0, offset)),
    }
    if search:
        params["search"] = search
    if collection_id:
        params["collectionId"] = collection_id
    return await _api("GET", "/drawings", params=params)


@mcp.tool()
async def get_drawing(drawing_id: str, include_files: bool = False) -> dict[str, Any]:
    """Lê um desenho. Por padrão omite preview e files para reduzir o payload."""
    data = await _api(
        "GET",
        f"/drawings/{drawing_id}",
        params={"omitPreview": "1"},
    )
    if not include_files:
        data.pop("files", None)
    return data


@mcp.tool()
async def create_drawing(
    name: str,
    elements: list[dict[str, Any]] | None = None,
    app_state: dict[str, Any] | None = None,
    collection_id: str | None = None,
) -> dict[str, Any]:
    """Cria um desenho. `elements` deve conter elementos Excalidraw completos."""
    payload: dict[str, Any] = {
        "name": name,
        "elements": elements or [],
        "appState": app_state or {},
    }
    if collection_id:
        payload["collectionId"] = collection_id
    return await _api("POST", "/drawings", json=payload)


@mcp.tool()
async def update_drawing(
    drawing_id: str,
    name: str | None = None,
    elements: list[dict[str, Any]] | None = None,
    app_state: dict[str, Any] | None = None,
    version: int | None = None,
) -> dict[str, Any]:
    """Atualiza nome, cena e/ou appState de um desenho."""
    payload: dict[str, Any] = {}
    if name is not None:
        payload["name"] = name
    if elements is not None:
        payload["elements"] = elements
    if app_state is not None:
        payload["appState"] = app_state
    if version is not None:
        payload["version"] = version
    if not payload:
        raise RuntimeError("Nada para atualizar")
    return await _api("PUT", f"/drawings/{drawing_id}", json=payload)


@mcp.tool()
async def append_elements(
    drawing_id: str,
    elements: list[dict[str, Any]],
) -> dict[str, Any]:
    """Anexa elementos completos ao final da cena, com controle de versão."""
    current = await _api("GET", f"/drawings/{drawing_id}", params={"omitPreview": "1"})
    current_elements = current.get("elements") or []
    incoming = []
    for element in elements:
        item = dict(element)
        if not item.get("id"):
            item["id"] = uuid.uuid4().hex
        incoming.append(item)

    return await _api(
        "PUT",
        f"/drawings/{drawing_id}",
        json={
            "elements": [*current_elements, *incoming],
            "version": current.get("version"),
        },
    )


@mcp.tool()
async def add_text(
    drawing_id: str,
    text: str,
    x: float = 40,
    y: float = 40,
    font_size: int = 20,
    color: str = "#1e1e1e",
) -> dict[str, Any]:
    """Atalho para adicionar um elemento de texto válido ao desenho."""
    return await append_elements(
        drawing_id,
        [_text_element(text, x=x, y=y, font_size=font_size, color=color)],
    )


@mcp.tool()
async def list_collections() -> Any:
    """Lista coleções do usuário dono do API key."""
    return await _api("GET", "/collections")


@mcp.tool()
async def create_collection(name: str) -> dict[str, Any]:
    """Cria uma coleção."""
    return await _api("POST", "/collections", json={"name": name})


class McpHttpApp:
    """ASGI wrapper: /health sem auth e Bearer token em /api/mcp."""

    def __init__(self, app: Any) -> None:
        self.app = app

    async def __call__(self, scope: dict[str, Any], receive: Any, send: Any) -> None:
        if scope.get("type") != "http":
            await self.app(scope, receive, send)
            return

        path = scope.get("path", "")
        if path == "/health":
            response = JSONResponse({"status": "ok", "service": "excalidash-mcp"})
            await response(scope, receive, send)
            return

        headers = {key.lower(): value for key, value in scope.get("headers", [])}
        auth = headers.get(b"authorization", b"").decode("latin-1")
        expected = f"Bearer {MCP_AUTH_TOKEN}" if MCP_AUTH_TOKEN else ""
        if not expected or not hmac.compare_digest(auth, expected):
            response = JSONResponse(
                {"error": "unauthorized", "message": "Bearer MCP_AUTH_TOKEN required"},
                status_code=401,
            )
            await response(scope, receive, send)
            return

        await self.app(scope, receive, send)


def main() -> None:
    app = McpHttpApp(mcp.streamable_http_app())
    uvicorn.run(app, host="127.0.0.1", port=MCP_PORT, log_level="info")


if __name__ == "__main__":
    main()
