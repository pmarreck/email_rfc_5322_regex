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
      spec = nixpkgs.lib.fileset.toSource {
        root = ./.;
        fileset = nixpkgs.lib.fileset.unions [
          ./LICENSE ./email.regex ./ruby_email_rfc_5322_regexp.rb
          ./cases.tsv ./check.rb ./check.pl ./rfc5322.ex ./check.exs ./suite.rb
        ];
      };
      revision = if self ? revCount && self ? rev
        then "r${toString self.revCount}-${builtins.substring 0 6 self.rev}"
        else if self ? dirtyRev then "dirty" else "unknown";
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
          runner = pkgs.writeShellScript "check-email" ''
            cd ${spec} || exit 1
            exec ${pkgs.ruby_3_4}/bin/ruby suite.rb ${native}/bin/check-pcre2 ${pkgs.perl}/bin/perl \
              ${pkgs.beamMinimal28Packages.elixir}/bin/elixir
          '';
        in {
          default = pkgs.runCommand "email-regex-${revision}" {} ''
            mkdir -p $out/bin $out/share
            ln -s ${runner} $out/bin/check-email
            ln -s ${spec} $out/share/email-regex
            echo '${builtins.toJSON { inherit revision; commit = self.rev or null; }}' > $out/revision.json
          '';
        });
      checks = each (system: {
        conformance = nixpkgs.legacyPackages.${system}.runCommand "email-conformance" {} ''
          ${self.packages.${system}.default}/bin/check-email > $out
        '';
      });
    };
}
