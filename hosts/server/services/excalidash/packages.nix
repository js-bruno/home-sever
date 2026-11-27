# Pacotes Nix-native do ExcaliDash (frontend, backend e MCP).
#
# O ExcaliDash não publica um módulo NixOS. Este arquivo empacota o release
# v0.7.0 a partir do source, sem Docker/Podman:
#
#   - frontend: Vite build estático servido pelo nginx;
#   - backend:  Node + Express + Prisma/SQLite rodando como systemd service;
#   - MCP:      servidor Python/FastMCP que fala com a REST API do backend.
#
# O backend usa Prisma 5.22.0. As engines oficiais dessa versão não existem no
# nixpkgs, então baixamos os binários oficiais da Prisma e os patchamos com
# autoPatchelf. O build foi validado no NixOS (better-sqlite3, bcrypt,
# `prisma generate` e conexão SQLite).

{ lib
, stdenv
, fetchFromGitHub
, fetchurl
, buildNpmPackage
, nodejs_26
, python3
, gnumake
, gcc
, openssl
, zlib
, autoPatchelfHook
, gzip
, writeShellApplication
}:

let
  version = "0.7.0";

  src = fetchFromGitHub {
    owner = "ZimengXiong";
    repo = "ExcaliDash";
    rev = "v${version}";
    hash = "sha256-AQZhzsd1aZ8Z0NCfgoCeY4Nwb7IDK8bql++is0g0MVA=";
  };

  # Prisma 5.22.0 usa o commit 605197351a3c8bdd595af2d2a9bc3025bca48ea2.
  # Binários oficiais para linux x86_64/glibc, patchados para NixOS.
  prismaBase = "https://binaries.prisma.sh/all_commits/605197351a3c8bdd595af2d2a9bc3025bca48ea2/debian-openssl-3.0.x";

  fetchPrisma = name: hash: fetchurl {
    inherit name hash;
    url = "${prismaBase}/${name}.gz";
  };

  prismaEngines = stdenv.mkDerivation {
    pname = "excalidash-prisma-engines";
    inherit version;

    srcs = [
      (fetchPrisma "libquery_engine.so.node" "sha256-ETwMIJMjMgZmjH6QGD7GVwYYlyx9mo2ydEeunFViCjQ=")
      (fetchPrisma "schema-engine" "sha256-rzzzPHOpUM3GJvkhU08lQ7rNspdq3RKxMRRW9YZtvhU=")
      (fetchPrisma "query-engine" "sha256-Pl/YpYu326qqpbVfczM5RxB8iWXZlewG9vToqzSPIQo=")
      (fetchPrisma "prisma-fmt" "sha256-iZuomC/KaLF0fQy6RVHwk2qq4DRaG3xj+sWmtLofiMU=")
    ];

    nativeBuildInputs = [ autoPatchelfHook gzip ];
    buildInputs = [ openssl zlib stdenv.cc.cc.lib ];

    dontUnpack = true;

    installPhase = ''
      mkdir -p $out/bin $out/lib
      gzip -dc ${fetchPrisma "libquery_engine.so.node" "sha256-ETwMIJMjMgZmjH6QGD7GVwYYlyx9mo2ydEeunFViCjQ="} > $out/lib/libquery_engine.node
      gzip -dc ${fetchPrisma "schema-engine" "sha256-rzzzPHOpUM3GJvkhU08lQ7rNspdq3RKxMRRW9YZtvhU="} > $out/bin/schema-engine
      gzip -dc ${fetchPrisma "query-engine" "sha256-Pl/YpYu326qqpbVfczM5RxB8iWXZlewG9vToqzSPIQo="} > $out/bin/query-engine
      gzip -dc ${fetchPrisma "prisma-fmt" "sha256-iZuomC/KaLF0fQy6RVHwk2qq4DRaG3xj+sWmtLofiMU="} > $out/bin/prisma-fmt
      chmod +x $out/bin/*
    '';
  };

  backend = buildNpmPackage {
    pname = "excalidash-backend";
    inherit version;
    src = "${src}/backend";

    nodejs = nodejs_26;
    npmDepsHash = "sha256-Iht9MBH7Dqla7a5QnmWw2ZO01kDYENbbSuxonPmwMSE=";

    # O npm 11 roda scripts em sandbox separado. Desligamos o rebuild geral e
    # recompilamos só os módulos nativos necessários.
    npmRebuildFlags = [ "--ignore-scripts" ];

    nativeBuildInputs = [ python3 gnumake gcc openssl ];

    env = {
      PRISMA_SCHEMA_ENGINE_BINARY = "${prismaEngines}/bin/schema-engine";
      PRISMA_QUERY_ENGINE_BINARY = "${prismaEngines}/bin/query-engine";
      PRISMA_QUERY_ENGINE_LIBRARY = "${prismaEngines}/lib/libquery_engine.node";
      PRISMA_FMT_BINARY = "${prismaEngines}/bin/prisma-fmt";
    };

    postPatch = ''
      sed -i 's/binaryTargets = .*/binaryTargets = ["native"]/' prisma/schema.prisma

      substituteInPlace src/index.ts \
        --replace 'const uploadDir = path.resolve(__dirname, "../uploads");' \
                'const uploadDir = process.env.EXCALIDASH_UPLOAD_DIR ? path.resolve(process.env.EXCALIDASH_UPLOAD_DIR) : path.resolve(__dirname, "../uploads");'
    '';

    preBuild = ''
      npm rebuild better-sqlite3 bcrypt
    '';

    npmBuildScript = "build";

    installPhase = ''
      mkdir -p $out/lib/excalidash-backend

      # Ferramentas de build não são necessárias em runtime.
      npm prune --omit=dev --ignore-scripts

      cp -a dist node_modules package.json $out/lib/excalidash-backend/

      mkdir -p $out/lib/excalidash-backend/prisma/migrations
      cp prisma/schema.prisma $out/lib/excalidash-backend/prisma/
      cp -a prisma/migrations/sqlite/. $out/lib/excalidash-backend/prisma/migrations/
    '';
  };

  frontend = buildNpmPackage {
    pname = "excalidash-frontend";
    inherit version;
    src = "${src}/frontend";

    nodejs = nodejs_26;
    npmDepsHash = "sha256-6gkzqyHL54DTvbbAaXy4CH5LXeujeRL2NJ+5WCQ0OyE=";

    # O vite.config.ts lê ../VERSION; o source de frontend é copiado isolado.
    postPatch = ''
      echo "${version}" > ../VERSION
    '';

    npmBuildScript = "build";

    installPhase = ''
      mkdir -p $out
      cp -a dist $out/dist
    '';
  };

  mcpPython = python3.withPackages (ps: [
    ps.mcp
    ps.httpx
    ps.uvicorn
  ]);

  mcp = writeShellApplication {
    name = "excalidash-mcp";
    runtimeInputs = [ mcpPython ];
    text = ''
      exec python ${./mcp_server.py}
    '';
  };
in
{
  inherit backend frontend mcp prismaEngines src;
}
