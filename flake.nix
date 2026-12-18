{
  description = "RFC 5322 regex and native conformance tests";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    pcre2 = {
      url = "github:pmarreck/pcre2/9e289ee484482a286460f2691b2d4d5cca00df46";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, pcre2 }:
    let
      each = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
    in {
      packages = each (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          native = pkgs.stdenv.mkDerivation {
            name = "check-pcre2";
            strictDeps = true;
            dontUnpack = true;
            buildInputs = [ pcre2.packages.${system}.default pkgs.jansson ];
            buildPhase = ''
              $CC -std=c11 -Wall -Wextra -Werror -O2 ${./check.c} -o check-pcre2 -lpcre2-8 -ljansson
            '';
            installPhase = "install -Dm755 check-pcre2 $out/bin/check-pcre2";
          };
        in {
          default = pkgs.writeShellScriptBin "check-email" ''
            exec ${pkgs.ruby_3_4}/bin/ruby ${./suite.rb} ${native}/bin/check-pcre2
          '';
        });
    };
}
