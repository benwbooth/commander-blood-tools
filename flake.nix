{
  description = "Commander Blood media extraction and reverse-engineering tools";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      # Build in a persistent target directory (/var/tmp/cargo-nix, exposed
      # to the sandbox by the system flake) so rebuilds only recompile what
      # changed. Falls back to a throwaway directory when it isn't there.
      # CARGO_HOME is the build's own. The dev profile (incremental), but
      # optimized as for everyday use: -O3, no debug info, no debug
      # assertions or overflow checks, whatever Cargo.toml says.
      persistentCargo =
        { name, cargoDeps, cargoArgs }:
        ''
            runHook preBuild
            workDir=$TMPDIR/cargo-nix
            if [ -w /var/tmp/cargo-nix ]; then
              workDir=/var/tmp/cargo-nix/${name}
            fi
            # The store vendor copy only changes with Cargo.lock; the per-build
            # copy gets new mtimes, which would rebuild every dependency.
            # A fixed path for the vendored crates (a symlink, set under the lock
            # below): cargo fingerprints each dependency by its path, so a new
            # vendor folder in the store (any Cargo.lock change) rebuilt them all.
            sed -i "s|^directory = .*|directory = \"$workDir/vendor\"|" "$NIX_BUILD_TOP/.cargo/config.toml"
            (
              # Writable by everyone: each build may run as a different nixbld
              # user. Kept to this subshell so the outputs get normal modes.
              umask 000
              mkdir -p "$workDir/src" "$workDir/target"
              touch "$workDir"
              # One build at a time in this directory: devloop's builds of the
              # working tree (home-services devloop/nix-dev-build) run these
              # same steps, and two syncs into src/ would mix their files.
              exec {lock}>>"$workDir/.lock"
              flock "$lock"
              ln -sfn ${cargoDeps} "$workDir/vendor.new" && mv -fT "$workDir/vendor.new" "$workDir/vendor"
              # Nix seeds GCC with the output's hash (-frandom-seed), which
              # differs per commit and in devloop's builds; bindgen reruns on
              # any change to its clang flags, and everything above it with
              # it. A fixed seed keeps builds deterministic and reusable.
              for v in $(env | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*-frandom-seed=.*/\1/p'); do
                case ''${!v} in *-frandom-seed=*)
                  export "$v=$(sed 's/-frandom-seed=[^ ]*/-frandom-seed=${name}/g' <<<"''${!v}")" ;;
                esac
              done
              # Only rewrite files whose content changed (cargo checks mtimes).
              rsync -rc --no-times --no-perms --chmod=a+rwX --delete ./ "$workDir/src/"
              # mold links several times faster than the default linker.
              export RUSTFLAGS="''${RUSTFLAGS:-} -C link-arg=-fuse-ld=mold"
              # The linker wrapper rejects output paths outside the build dir.
              export NIX_ENFORCE_PURITY=0
              cd "$workDir/src"
              # cxx-qt copies its QML exports with fs::copy, which also
              # chmods the destination: that fails on a file left by another
              # nixbld user. The exports are regenerated every build anyway.
              rm -rf "$workDir/target/cxxqt"
              # Build scripts that copy files out of the read-only store
              # (fs::copy keeps the mode): libsqlite3-sys its bindings,
              # libssh2-sys and lzfse-sys their headers. A copy left by
              # another nixbld user is read-only to this one and the script
              # panics (lzfse.h, 2026-11-25). Any build-script run whose out/
              # holds a file this user can't write goes, fingerprint
              # included: with only out/ removed cargo still thinks the
              # script ran and the crate then fails to find its outputs.
              for d in "$workDir"/target/*/build/*; do
                [ -d "$d/out" ] || continue
                if [ -n "$(find "$d/out" -type f ! -writable -print -quit 2>/dev/null)" ]; then
                  rm -rf "$d" "$(dirname "$(dirname "$d")")/.fingerprint/$(basename "$d")"
                  continue
                fi
              done
              # fs::copy also chmods its destination, which only the owner
              # may: a writable file another nixbld user left in a build
              # script's out/ still fails (tree-sitter's stdlib-symbols.txt,
              # 2026-11-30). Copy such files over themselves (mode and times
              # kept) so this user owns them; cheaper than rerunning scripts.
              find "$workDir"/target -path '*/build/*/out/*' -type f ! -user "$(id -u)" -print0 2>/dev/null |
                while IFS= read -r -d "" f; do
                  cp -p "$f" "$f.own" 2>/dev/null && mv -f "$f.own" "$f" || rm -f "$f.own"
                done
              # A build script that copies a read-only file out of the store
              # (libsqlite3-sys's bindgen.rs) leaves a read-only copy, and its next
              # run can't copy over it: make such files writable first.
              find "$workDir"/target -path '*/build/*/out/*' -type f -user "$(id -u)" ! -perm -u+w \
                -exec chmod a+rwX {} + 2>/dev/null || true
              # The dev profile for incremental builds, but optimized as for
              # everyday use (it's the installed app): -O3, no debug info, no
              # debug assertions or overflow checks, whatever Cargo.toml's
              # dev profile says (it's for quick test builds).
              CARGO_PROFILE_DEV_OPT_LEVEL=3 CARGO_PROFILE_DEV_DEBUG=false \
              CARGO_PROFILE_DEV_DEBUG_ASSERTIONS=false CARGO_PROFILE_DEV_OVERFLOW_CHECKS=false \
              CARGO_HOME="$NIX_BUILD_TOP/.cargo" CARGO_TARGET_DIR="$workDir/target" \
                cargo build ${cargoArgs} --offline --locked -j "$NIX_BUILD_CORES"
              find "$workDir/target" -mindepth 1 -user "$(id -u)" ! -perm -o+w -exec chmod a+rwX {} + 2>/dev/null || true
            )
            ln -sfn "$workDir/target" target
            runHook postBuild
          '';
      mkDosboxStagingCbtest =
        pkgs:
        let
          patchedDosboxStaging = pkgs.dosbox-staging.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              ./re/tools/dosbox_staging_manymouse_modern_minors.patch
            ];
          });
        in
        pkgs.runCommand "dosbox-staging-cbtest-${patchedDosboxStaging.version}" { } ''
          mkdir -p "$out/bin"
          ln -s ${patchedDosboxStaging}/bin/dosbox-staging \
            "$out/bin/dosbox-staging-cbtest"
        '';
    in
    {
      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate =
              pkg:
              builtins.elem (nixpkgs.lib.getName pkg) [
                "open-watcom-bin"
                "open-watcom-bin-unwrapped"
              ];
          };
          # Graphics runtime libraries that windowing crates (winit, minifb,
          # softbuffer) dlopen at startup. On Nix these live in isolated store
          # paths rather than a global /usr/lib, so they must be put on
          # LD_LIBRARY_PATH explicitly or the dlopen fails at EventLoop init.
          # (The engine's x11rb backend is pure-Rust protocol-over-socket and
          # needs none of these, but they make the shell work for any graphics
          # tooling and let winit/minifb run under Xvfb.)
          graphicsLibs = with pkgs; [
            libx11
            libxcursor
            libxi
            libxrandr
            libxcb
            libxkbcommon
            sdl3
            wayland
            libGL
            vulkan-loader
            alsa-lib
          ];
        in
        {
          default = pkgs.mkShell {
            FLAKE_INPUTS = builtins.concatStringsSep ":" (
              map (input: input.outPath) (builtins.attrValues (builtins.removeAttrs inputs [ "self" ]))
            );

            packages =
              (with pkgs; [
                cargo
                clippy
                curl
                dosbox-staging
                dosbox-x
                ffmpeg
                imagemagick
                jq
                libvpx
                llvmPackages.llvm
                nasm
                p7zip
                pkg-config
                alsa-lib
                libxcb
                sdl3
                vulkan-tools
                # unicorn: the ORACLE for the recomp pipeline. re/tools/auto_oracle.py and
                # gen_oracle_vectors.py run the REAL DOS code under it to produce the
                # input->output vectors src/recomp's tests replay, so without it the
                # bit-exactness checks cannot be REGENERATED (the committed vectors still
                # replay fine). README_oracle.md called this out as "not yet in the nix
                # flake -- add it there to make this a permanent test".
                (python3.withPackages (
                  ps: with ps; [
                    capstone
                    numpy
                    pillow
                    unicorn
                  ]
                ))
                (mkDosboxStagingCbtest pkgs)
                ripgrep
                rustPlatform.bindgenHook
                rust-analyzer
                rustc
                rustfmt
                xdotool
                xorg-server
                xterm
              ])
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isx86_64 [
                pkgs.open-watcom-bin
              ];
            RUST_BACKTRACE = "1";

            shellHook = ''
              export FFMPEG="${pkgs.ffmpeg}/bin/ffmpeg"
              export FFPROBE="${pkgs.ffmpeg}/bin/ffprobe"
              export SEVENZIP="${pkgs.p7zip}/bin/7z"
              export LD_LIBRARY_PATH="/run/opengl-driver/lib:${pkgs.lib.makeLibraryPath graphicsLibs}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            '';
          };
        }
      );

      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          cargoDeps = pkgs.rustPlatform.importCargoLock { lockFile = ./Cargo.lock; };
        in
        rec {
          default = commander-blood;
          commander-blood = pkgs.rustPlatform.buildRustPackage {
            pname = "commander-blood";
            version = "0.1.0";
            src = pkgs.lib.fileset.toSource {
              root = ./.;
              fileset = pkgs.lib.fileset.unions [
                ./Cargo.toml
                ./Cargo.lock
                ./src
                ./crates/commander-blood-formats
                ./crates/commander-blood-game
                ./crates/commander-blood-script-compiler
                ./localization
                ./re/descript
                ./re/vm/big-bug-bang-profiles
                ./re/vm/contact-manifest
                ./re/vm/profiles
              ];
            };
            inherit cargoDeps;
            # Incremental and optimized: devloop builds this package on every
            # commit, so small changes must rebuild fast.
            buildPhase = persistentCargo {
              name = "commander-blood";
              inherit cargoDeps;
              cargoArgs = "--profile dev -p commander-blood-game --bin commander-blood --bin big-bug-bang";
            };
            nativeBuildInputs = with pkgs; [
              makeWrapper
              pkg-config
              rustPlatform.bindgenHook
              rsync
              mold
              flock
            ];
            buildInputs = with pkgs; [
              alsa-lib
              libGL
              libvpx
              libx11
              libxcb
              libxcursor
              libxi
              libxkbcommon
              libxrandr
              sdl3
              vulkan-loader
              wayland
            ];
            doCheck = false;
            installPhase = ''
              runHook preInstall
              install -Dm755 target/debug/commander-blood "$out/bin/commander-blood"
              install -Dm755 target/debug/big-bug-bang "$out/bin/big-bug-bang"
              install -Dm444 crates/commander-blood-game/assets/commander-blood.png \
                "$out/share/icons/hicolor/256x256/apps/commander-blood.png"
              install -Dm444 crates/commander-blood-game/assets/commander-blood.desktop \
                "$out/share/applications/commander-blood.desktop"
              install -Dm444 crates/commander-blood-game/assets/big-bug-bang.desktop \
                "$out/share/applications/big-bug-bang.desktop"
              install -Dm444 re/descript/DESCRIPT.descript \
                "$out/share/commander-blood/re/descript/DESCRIPT.descript"
              install -Dm444 re/descript/big-bug-bang/DESCRIPT.descript \
                "$out/share/commander-blood/re/descript/big-bug-bang/DESCRIPT.descript"
              mkdir -p "$out/share/commander-blood/re/vm/profiles"
              install -m444 re/vm/profiles/script*.blood \
                "$out/share/commander-blood/re/vm/profiles/"
              mkdir -p "$out/share/commander-blood/re/vm/big-bug-bang-profiles"
              install -m444 re/vm/big-bug-bang-profiles/script*.blood \
                "$out/share/commander-blood/re/vm/big-bug-bang-profiles/"
              runHook postInstall
            '';
            postFixup = ''
              for game in commander-blood big-bug-bang; do
              wrapProgram "$out/bin/$game" \
                --prefix LD_LIBRARY_PATH : \
                  "/run/opengl-driver/lib:${
                    pkgs.lib.makeLibraryPath (
                      with pkgs;
                      [
                        alsa-lib
                        libGL
                        libvpx
                        libx11
                        libxcb
                        libxcursor
                        libxi
                        libxkbcommon
                        libxrandr
                        sdl3
                        vulkan-loader
                        wayland
                      ]
                    )
                  }"
              done
            '';
            meta = {
              description = "Modern SDL3 and wgpu ports of Commander Blood and Big Bug Bang";
              mainProgram = "commander-blood";
              platforms = pkgs.lib.platforms.linux;
            };
          };
          dosbox-staging-cbtest = mkDosboxStagingCbtest pkgs;
        }
      );

      apps = forAllSystems (
        system:
        nixpkgs.lib.genAttrs [ "commander-blood" "big-bug-bang" ] (game: {
          type = "app";
          program = "${inputs.self.packages.${system}.commander-blood}/bin/${game}";
        })
      );

      formatter = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        pkgs.nixfmt
      );
    };
}
