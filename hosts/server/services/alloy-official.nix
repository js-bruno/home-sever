{ lib, stdenv, fetchurl, unzip, autoPatchelfHook, patchelf, glibc, systemd }:

stdenv.mkDerivation rec {
  pname = "grafana-alloy-bin";
  version = "1.16.0";

  src = fetchurl {
    url = "https://github.com/grafana/alloy/releases/download/v${version}/alloy-linux-amd64.zip";
    hash = "sha256-61WWWUSYwy6OQAaU6ay0qRdv5STNvD2cy+Wwr+WgL5w=";
  };

  nativeBuildInputs = [ unzip autoPatchelfHook patchelf ];
  buildInputs = [ glibc systemd ];

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 alloy-linux-amd64 $out/bin/alloy
    runHook postInstall
  '';

  # O alloy carrega libsystemd via dlopen (journal), então precisa estar no rpath.
  postFixup = ''
    patchelf --add-rpath "${lib.getLib systemd}/lib" $out/bin/alloy
  '';

  meta.mainProgram = "alloy";
}
