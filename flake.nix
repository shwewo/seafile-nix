{
  description = "Seafile desktop + Android clients with mTLS, built from pristine upstream tags plus a small patch per component.";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      lib = nixpkgs.lib;

      # Upstream pins, one per component. This is the only place versions
      # live — bump `rev` to a new upstream tag and update `hash` (nix will
      # print the correct value on a failed build, or use
      # `nix-prefetch-github <owner> <repo> --rev <tag>`).
      #
      # Each component gets nix/patches/<name>-mtls.patch applied on top via
      # pkgs.applyPatches (see nix/default.nix). If a patch fails to apply
      # after a version bump, only look at the failing hunk — a `.rej` file,
      # or `<<<<<<<` markers left in the source tree — and reconcile just
      # those few lines, not the surrounding file.
      versions = {
        seafile = {
          owner = "haiwen";
          repo = "seafile";
          rev = "v9.0.22";
          hash = "sha256-vVrDbKYrxF9puL8Ak+EEYZahKcRs/D/+TGDNtynimEc=";
        };
        # Pinned to the same tag as `seafile` (core) — the two are
        # released in lockstep upstream and seafile-client links against
        # libseafile's headers, so keeping both at the same tag avoids an
        # ABI/constant skew (e.g. a client-side error case referencing a
        # SYNC_ERROR_ID_* enum value the core headers don't have yet).
        seafile-client = {
          owner = "haiwen";
          repo = "seafile-client";
          rev = "v9.0.22";
          hash = "sha256-aejBOYpmvPDEma7sJG4RvRgCpXT3DEv/gqOGexv21/Y=";
        };
        seadrive-fuse = {
          owner = "haiwen";
          repo = "seadrive-fuse";
          rev = "v3.0.28";
          hash = "sha256-tSwvfM6TNl7UfyWCtVoFLJvwx+/aXjwGF7RC97S1teI=";
        };
        seadrive-gui = {
          owner = "haiwen";
          repo = "seadrive-gui";
          rev = "v3.0.28";
          hash = "sha256-qA4Cx6FcoCs8Y1i22/CBzRSu9rUwudRgIZg9Y2DBvwU=";
        };
        seadroid = {
          owner = "haiwen";
          repo = "seadroid";
          rev = "v4.0.16";
          hash = "sha256-6OiUwvbBRS3vOWiRW2xkGshoEfGp0C5QFDYpqiSlN9M=";
        };
      };

      forSystem =
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnsupportedSystem = true;
            # The Android SDK license (for the seadroid dev shell, see nix/android.nix).
            config.allowUnfree = true;
            config.android_sdk.accept_license = true;
          };

          result = import ./nix/default.nix {
            inherit pkgs lib versions;
          };

          packages = result.packages // { default = result.packages.seafile-client; };
        in
        {
          inherit packages;
          devShells = result.devShells;
        };

      combined = lib.genAttrs systems forSystem;
    in
    {
      packages = lib.mapAttrs (_: v: v.packages) combined;
      devShells = lib.mapAttrs (_: v: v.devShells) combined;
    };
}
