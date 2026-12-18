{ pkgs }:
let
  release = {
    x86_64-linux = { asset = "linux_x86_64"; hash = "sha256-QPPkP3YtvxhZcgFzmm9kW63NBe2/nqNTgFxUU6kzbP0="; };
    aarch64-linux = { asset = "linux_arm64"; hash = "sha256-Y1w4oBKP3HfP5PIl7NLiE+JPBP5l48y6/qXKIOBB0B8="; };
    aarch64-darwin = { asset = "macos_apple_silicon"; hash = "sha256-YUPtfrK1vrrvpsS0j5fe3g6XZE1P3gdrYlgHbL7PxQQ="; };
  }.${pkgs.stdenv.hostPlatform.system};
in pkgs.stdenvNoCC.mkDerivation {
  pname = "roc";
  version = "0.1.0";
  src = pkgs.fetchurl {
    url = "https://github.com/roc-lang/roc/releases/download/0.1.0/roc-${release.asset}-0.1.0.tar.gz";
    inherit (release) hash;
  };
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    install -Dm755 "$(find . -name roc -type f)" "$out/bin/roc"
  '';
}
