{ stdenv, fetchurl, unzip }:

stdenv.mkDerivation rec {
  pname = "grafana-loki-bin";
  version = "3.7.4";

  src = fetchurl {
    url = "https://github.com/grafana/loki/releases/download/v${version}/loki-linux-amd64.zip";
    hash = "sha256-S08X/JQWvSCZ2sgV7eGqwVqg+NGiEiXgiQl5a5mqrVk=";
  };

  nativeBuildInputs = [ unzip ];

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 loki-linux-amd64 $out/bin/loki
    runHook postInstall
  '';

  meta.mainProgram = "loki";
}
