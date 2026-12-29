# Core derivations: patched seaf-daemon (seafile-shared) and Qt client.
{
  pkgs,
  lib,
  version,
  seafileSrc,
  seafileClientSrc,
}:

let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  # libwebsockets 4.5.3-4.5.8 calls OPENSSL_cleanup() when its last context is
  # destroyed, which permanently disables OpenSSL for the whole process.
  # seaf-daemon and seadrive-fuse destroy their only context on every
  # notification reconnect, so syncing stops and the daemon then segfaults
  # inside libcurl. Backport of upstream d1c1276e; drop once nixpkgs has
  # libwebsockets >= 5.0.0 (the --replace-fail will fail then).
  libwebsockets = pkgs.libwebsockets.overrideAttrs (old: {
    postPatch =
      (old.postPatch or "")
      + ''
        substituteInPlace lib/tls/openssl/openssl-tls.c \
          --replace-fail "OPENSSL_cleanup();" ""
      '';
  });

  # Fails to build if a notification reconnect would break TLS (see above).
  lws-openssl-test =
    pkgs.runCommandCC "lws-openssl-test"
      { buildInputs = [ libwebsockets pkgs.openssl pkgs.libuv ]; }
      ''
        $CC -Wall ${./tests/lws-openssl-test.c} -o test -lwebsockets -lssl -lcrypto
        ./test | tee $out
      '';

  seafile-shared = (pkgs.seafile-shared.override { inherit libwebsockets; }).overrideAttrs (old: {
    inherit version;
    src = seafileSrc;
    postPatch =
      (old.postPatch or "")
      + lib.optionalString isDarwin ''
        substituteInPlace lib/Makefile.am \
          --replace-fail "sed -i ${"''"} -e" "sed -i -e"
      '';
    meta =
      old.meta
      // lib.optionalAttrs isDarwin {
        platforms = old.meta.platforms ++ lib.platforms.darwin;
      };
  });

  # bundleApp: true  → Resources/seaf-daemon path (for Seafile.app packaging)
  # bundleApp: false → seaf-daemon on PATH via nix wrapper (store-native, like Linux)
  mkSeafileClient =
    bundleApp:
    (pkgs.seafile-client.override {
      inherit seafile-shared;
      withShibboleth = false;
    }).overrideAttrs
      (old: {
        inherit version;
        src = seafileClientSrc;
        # The old cctools ld64 (1010.6) crashes (SIGTRAP) linking the large Qt
        # applet on aarch64-darwin under nixpkgs 26.11; use LLVM's lld instead.
        nativeBuildInputs =
          (old.nativeBuildInputs or [ ])
          ++ lib.optional isDarwin pkgs.lld;
        cmakeFlags =
          (old.cmakeFlags or [ ])
          ++ [
            "-DBUILD_CLIENT_SSO_SUPPORT=ON"
            "-DBUILD_SHIBBOLETH_SUPPORT=OFF"
          ]
          ++ lib.optionals isDarwin [
            "-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld"
            "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld"
          ];
        # nixpkgs' fix_build_with_QT6.patch targets v9.0.20; its message-poller.cpp
        # hunk is upstream since v9.0.21, so apply only its CMake part (find qmake6).
        patches = [ ];
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace CMakeLists.txt \
              --replace-fail 'FIND_PROGRAM(qmake_executable NAMES qmake qmake.exe)' 'FIND_PROGRAM(qmake_executable NAMES qmake6)' \
              --replace-fail 'bash -c "qmake --version|' 'bash -c "''${qmake_executable} --version|'
          ''
          # nixpkgs 26.11 ships Darwin deps built for macOS 13/14; the client
          # hardcodes a deployment target of 11. Bump it to match so lld doesn't
          # warn about linking newer dylibs into an older-targeted binary.
          + lib.optionalString isDarwin ''
            substituteInPlace CMakeLists.txt \
              --replace-fail 'SET(CMAKE_OSX_DEPLOYMENT_TARGET "11")' 'SET(CMAKE_OSX_DEPLOYMENT_TARGET "14")'
          ''
          + lib.optionalString (isDarwin && bundleApp) ''
            substituteInPlace src/utils/utils.h \
              --replace-fail '#if defined(XCODE_APP)' '#if 1'
          '';
        meta =
          old.meta
          // lib.optionalAttrs isDarwin {
            platforms = old.meta.platforms ++ lib.platforms.darwin;
          };
      });

  # Store-native client: seaf-daemon comes from seafile-shared via wrapped PATH.
  seafile-client = mkSeafileClient false;

  # Only used when assembling a relocatable .app bundle.
  seafile-client-app = mkSeafileClient true;

in
{
  inherit libwebsockets lws-openssl-test seafile-shared seafile-client seafile-client-app;
}