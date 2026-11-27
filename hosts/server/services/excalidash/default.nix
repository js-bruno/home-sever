# ExcaliDash Nix-native + MCP
#
# - backend Node/Express/Prisma em 127.0.0.1:8000, como serviço systemd;
# - frontend Vite estático servido pelo nginx;
# - servidor MCP (FastMCP) em 127.0.0.1:8096, exposto em /api/mcp;
# - SQLite e uploads em /var/lib/excalidash;
# - sem Docker/Podman.
#
# O backend usa um API key do próprio ExcaliDash (criado na UI) para o MCP.
# O endpoint MCP tem um token próprio (MCP_AUTH_TOKEN) para os clientes.

{ config, lib, pkgs, ... }:

let
  packages = pkgs.callPackage ./packages.nix { };

  stateDir = "/var/lib/excalidash";
  envFile = "${stateDir}/env";
  port = 8000;
  mcpPort = 8096;

  prismaEnv = {
    PRISMA_SCHEMA_ENGINE_BINARY = "${packages.prismaEngines}/bin/schema-engine";
    PRISMA_QUERY_ENGINE_BINARY = "${packages.prismaEngines}/bin/query-engine";
    PRISMA_QUERY_ENGINE_LIBRARY = "${packages.prismaEngines}/lib/libquery_engine.node";
    PRISMA_FMT_BINARY = "${packages.prismaEngines}/bin/prisma-fmt";
  };

  prestart = pkgs.writeShellApplication {
    name = "excalidash-prestart";
    runtimeInputs = [ pkgs.coreutils pkgs.nodejs_26 ];
    text = ''
      set -eu

      install -d -m 0700 \
        /var/lib/excalidash/data \
        /var/lib/excalidash/uploads \
        /var/lib/excalidash/backups

      schema=${packages.backend}/lib/excalidash-backend/prisma/schema.prisma
      prisma=${packages.backend}/lib/excalidash-backend/node_modules/.bin/prisma

      deploy() {
        "$prisma" migrate deploy --schema "$schema"
      }

      if ! deploy; then
        # P3009: uma execução anterior morta no meio (timeout de start do
        # systemd) deixou a migration sem finished_at e o Prisma recusa todo
        # deploy futuro. No SQLite as statements já commitadas são reaplicadas
        # de forma idempotente antes de marcar a migration como aplicada.
        "${pkgs.nodejs_26}/bin/node" ${./recover-migrations.js} \
          /var/lib/excalidash/data/dev.db \
          ${packages.backend}/lib/excalidash-backend/prisma/migrations || exit 1
        deploy
      fi
    '';
  };

  # Configuração comum aos vhosts. O backend e o MCP são sempre locais; o
  # vhost público só aceita a VPS e a LAN, e o vhost LAN só aceita a LAN.
  mkExcalidashVhost = { public }: {
    root = "${packages.frontend}/dist";



    extraConfig = ''
      client_max_body_size 50m;

      add_header X-Frame-Options "DENY" always;
      add_header X-Content-Type-Options "nosniff" always;
      add_header Referrer-Policy "strict-origin-when-cross-origin" always;
      add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
      add_header Content-Security-Policy "default-src 'self'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'; frame-src https:; script-src 'self'; style-src 'self' 'unsafe-inline'; font-src 'self' data:; img-src 'self' data: blob: https:; connect-src 'self' https: ws: wss:;" always;

      ${if public then ''
        allow 192.168.15.0/24;
        allow 10.88.88.1;
        allow 127.0.0.1;
        deny all;
      '' else ''
        allow 192.168.15.0/24;
        allow 127.0.0.1;
        deny all;
      ''}
    '';

    locations = {
      "/" = {
        tryFiles = "$uri $uri/ /index.html";
      };

      # O location mais específico vence o /api/ abaixo.
      "/api/mcp" = {
        recommendedProxySettings = false;
        proxyPass = "http://127.0.0.1:${toString mcpPort}/api/mcp";
        extraConfig = ''
          proxy_http_version 1.1;
          proxy_buffering off;
          proxy_request_buffering off;
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP ${if public then "$http_x_real_ip" else "$remote_addr"};
          proxy_set_header X-Forwarded-For ${if public then "$http_x_forwarded_for" else "$remote_addr"};
          proxy_set_header X-Forwarded-Proto ${if public then "$http_x_forwarded_proto" else "$scheme"};
          proxy_set_header Connection "";
        '';
      };

      "/api/" = {
        recommendedProxySettings = false;
        proxyPass = "http://127.0.0.1:${toString port}/";
        extraConfig = ''
          proxy_http_version 1.1;
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP ${if public then "$http_x_real_ip" else "$remote_addr"};
          proxy_set_header X-Forwarded-For ${if public then "$http_x_forwarded_for" else "$remote_addr"};
          proxy_set_header X-Forwarded-Proto ${if public then "$http_x_forwarded_proto" else "$scheme"};
          proxy_read_timeout 300s;
          proxy_send_timeout 300s;
        '';
      };

      "/socket.io/" = {
        recommendedProxySettings = false;
        proxyPass = "http://127.0.0.1:${toString port}/socket.io/";
        proxyWebsockets = true;
        extraConfig = ''
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP ${if public then "$http_x_real_ip" else "$remote_addr"};
          proxy_set_header X-Forwarded-For ${if public then "$http_x_forwarded_for" else "$remote_addr"};
          proxy_set_header X-Forwarded-Proto ${if public then "$http_x_forwarded_proto" else "$scheme"};
        '';
      };

      "= /index.html" = {
        extraConfig = ''
          expires -1;
        '';
        tryFiles = "/index.html =404";
      };

      "~* \\.(js|css|png|jpg|jpeg|gif|ico|svg|woff|woff2|ttf|eot)$" = {
        extraConfig = ''
          expires 1y;
        '';
      };
    };
  };

in
{
  users.groups.excalidash = { };
  users.users.excalidash = {
    isSystemUser = true;
    group = "excalidash";
    home = stateDir;
    createHome = false;
    description = "ExcaliDash backend/MCP";
  };

  systemd.services.excalidash-secrets = {
    description = "Generate ExcaliDash secrets";
    wantedBy = [ "multi-user.target" ];
    before = [ "excalidash-backend.service" "excalidash-mcp.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "excalidash";
      Group = "excalidash";
      StateDirectory = "excalidash";
      StateDirectoryMode = "0700";
      UMask = "0077";
    };

    path = [ pkgs.openssl pkgs.coreutils pkgs.gnugrep ];

    script = ''
      set -eu

      env_file=${lib.escapeShellArg envFile}

      if [ ! -s "$env_file" ]; then
        umask 077
        {
          echo "JWT_SECRET=$(openssl rand -hex 32)"
          echo "CSRF_SECRET=$(openssl rand -hex 32)"
          echo "API_KEY_HASH_PEPPER=$(openssl rand -hex 32)"
          echo "MCP_AUTH_TOKEN=$(openssl rand -hex 32)"
        } > "$env_file"
      fi

      # Mantém compatibilidade com um env criado antes do MCP existir.
      if ! grep -q '^MCP_AUTH_TOKEN=' "$env_file"; then
        echo "MCP_AUTH_TOKEN=$(openssl rand -hex 32)" >> "$env_file"
      fi
    '';
  };

  systemd.services.excalidash-backend = {
    description = "ExcaliDash backend (Node/Prisma/SQLite)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" "excalidash-secrets.service" ];
    requires = [ "excalidash-secrets.service" ];

    environment = {
      NODE_ENV = "production";
      PORT = toString port;
      BACKEND_HOST = "127.0.0.1";
      DATABASE_PROVIDER = "sqlite";
      DATABASE_URL = "file:${stateDir}/data/dev.db";
      EXCALIDASH_UPLOAD_DIR = "${stateDir}/uploads";
      FRONTEND_URL = "https://draw.thisdev.space,http://meuexcalidraw.com";
      TRUST_PROXY = "1";
      AUTH_MODE = "local";
      ENFORCE_HTTPS_REDIRECT = "false";
      FILE_UPLOAD_MAX_MB = "50";
      UPLOAD_MAX_MB = "50";
      BODY_LIMIT_MB = "50";
      BACKUP_SCHEDULE = "0 0 4 * * *";
      BACKUP_DIR = "${stateDir}/backups";
      BACKUP_RETENTION_DAYS = "14";
      SNAPSHOT_RETENTION_DAYS = "7";
      SNAPSHOT_MIN_INTERVAL_SECONDS = "300";
      UPDATE_CHECK_OUTBOUND = "false";
      HOME = stateDir;
    } // prismaEnv;

    serviceConfig = {
      Type = "simple";
      User = "excalidash";
      Group = "excalidash";
      WorkingDirectory = stateDir;
      EnvironmentFile = [ envFile ];
      StateDirectory = "excalidash";
      StateDirectoryMode = "0700";
      ExecStartPre = [ "${prestart}/bin/excalidash-prestart" ];
      ExecStart = "${pkgs.nodejs_26}/bin/node ${packages.backend}/lib/excalidash-backend/dist/index.js";
      Restart = "on-failure";
      RestartSec = 5;
      # Disco lento: 29 migrations passam dos 90s default do systemd, e o kill
      # no meio deixa a migration marcada como failed (P3009) para sempre.
      TimeoutStartSec = "15min";

      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      NoNewPrivileges = true;
      RestrictSUIDSGID = true;
      RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
    };
  };

  systemd.services.excalidash-mcp = {
    description = "ExcaliDash MCP server (REST API bridge)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" "excalidash-secrets.service" "excalidash-backend.service" ];
    requires = [ "excalidash-secrets.service" ];
    wants = [ "excalidash-backend.service" ];

    environment = {
      EXCALIDASH_API_URL = "http://127.0.0.1:${toString port}";
      MCP_PORT = toString mcpPort;
      HOME = stateDir;
    };

    serviceConfig = {
      Type = "simple";
      User = "excalidash";
      Group = "excalidash";
      WorkingDirectory = stateDir;
      EnvironmentFile = [ envFile ];
      ExecStart = "${packages.mcp}/bin/excalidash-mcp";
      Restart = "on-failure";
      RestartSec = 5;

      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      NoNewPrivileges = true;
      RestrictSUIDSGID = true;
      RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
    };
  };

  services.nginx.virtualHosts = {
    "meuexcalidraw.com" = mkExcalidashVhost { public = false; };
    "draw.thisdev.space" = mkExcalidashVhost { public = true; };
  };
}
