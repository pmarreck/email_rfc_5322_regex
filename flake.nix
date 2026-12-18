{
  description = "RFC 5322 regex and native conformance tests";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    roc-source = {
      url = "github:roc-lang/roc/ee835686f9eae076bee7422c26e7cf8deb20aa0e";
      flake = false;
    };
    pcre2 = {
      url = "github:pmarreck/pcre2/9e289ee484482a286460f2691b2d4d5cca00df46";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, pcre2, roc-source }:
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
          engine = pcre2.packages.${system}.default;
          roc = import ./roc-compiler.nix { inherit pkgs; };
          rocCheck = pkgs.stdenv.mkDerivation {
            name = "check-roc";
            strictDeps = true;
            src = nixpkgs.lib.fileset.toSource {
              root = ./.;
              fileset = nixpkgs.lib.fileset.unions [ ./check.roc ./main.roc ./Host.roc ./roc-host.c ];
            };
            nativeBuildInputs = [ roc ];
            buildInputs = [ engine pkgs.jansson ];
            buildPhase = ''
              export HOME="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
              roc fmt --check check.roc main.roc Host.roc
              roc check check.roc
              roc test check.roc
              roc glue ${roc-source}/src/glue/src/CGlue.roc generated main.roc
              roc build --target=${{
                x86_64-linux = "x64glibc";
                aarch64-linux = "arm64glibc";
                aarch64-darwin = "arm64mac";
              }.${system}} --output=libapp.a check.roc
              # Roc's static data object lacks a GNU stack note.
              $CC -Igenerated -std=c11 -Wall -Wextra -Werror -O2 roc-host.c libapp.a \
                ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "-Wl,-z,noexecstack"} \
                -lpcre2-8 -ljansson -lm -o check-roc
            '';
            installPhase = "install -Dm755 check-roc $out/bin/check-roc";
          };
          zig = pkgs.stdenv.mkDerivation {
            name = "check-zig";
            strictDeps = true;
            dontUnpack = true;
            nativeBuildInputs = [ pkgs.zig_0_16 ]
              ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.autoPatchelfHook;
            buildInputs = [ engine ];
            buildPhase = ''
              export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global"
              zig fmt --check ${./check.zig}
              zig build-exe -O ReleaseSafe -lc -fPIE \
                ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "-flld"} \
                -I${engine}/include ${engine}/lib/libpcre2-8.a \
                ${./check.zig} -femit-bin=check-zig
            '';
            installPhase = "install -Dm755 check-zig $out/bin/check-zig";
          };
          rust = pkgs.rustPlatform.buildRustPackage {
            pname = "check-rust";
            version = "0.1.0";
            src = nixpkgs.lib.fileset.toSource {
              root = ./.;
              fileset = nixpkgs.lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./check.rs ];
            };
            cargoLock.lockFile = ./Cargo.lock;
            nativeBuildInputs = [ pkgs.pkg-config pkgs.rustfmt ];
            buildInputs = [ engine ];
            preBuild = "cargo fmt --check";
            # pcre2-sys can silently fall back to a bundled PCRE2.
            postBuild = ''
              grep -F "cargo:rustc-link-search=native=${engine}/lib" \
                target/*/release/build/pcre2-sys-*/output
            '';
          };
          native = pkgs.stdenv.mkDerivation {
            name = "check-pcre2";
            strictDeps = true;
            dontUnpack = true;
            buildInputs = [ engine pkgs.jansson ];
            buildPhase = ''
              $CC -std=c11 -Wall -Wextra -Werror -O2 ${./check.c} -o check-pcre2 -lpcre2-8 -ljansson
            '';
            installPhase = "install -Dm755 check-pcre2 $out/bin/check-pcre2";
          };
          runner = pkgs.writeShellScript "check-email" ''
            cd ${spec} || exit 1
            exec ${pkgs.ruby_3_4}/bin/ruby suite.rb ${native}/bin/check-pcre2 ${pkgs.perl}/bin/perl \
              ${pkgs.beamMinimal28Packages.elixir}/bin/elixir ${rust}/bin/check-rust ${zig}/bin/check-zig \
              ${rocCheck}/bin/check-roc
          '';
        in {
          inherit roc;
          check-roc = rocCheck;
          check-rust = rust;
          check-zig = zig;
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
