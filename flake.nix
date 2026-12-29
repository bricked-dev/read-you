{
  description = "Description for the project";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";
    systems.url = "github:nix-systems/default-linux";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
  };

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake {inherit inputs;} {
      systems = import inputs.systems;

      perSystem = {
        lib,
        pkgs,
        self',
        system,
        ...
      }: let
        inherit (builtins) concatMap fromJSON head listToAttrs readFile;
        inherit (lib.attrsets) nameValuePair;
        inherit (lib.path) append;
        inherit (lib.strings) toCamelCase;
        inherit (pkgs) runCommand;
        inherit (pkgs.androidenv) composeAndroidPackages emulateApp;
        inherit (pkgs.stdenvNoCC) mkDerivation;

        linkFile = name: derivationArgs: src:
          runCommand name {} ''
            ln --symbolic ${src} $out
          '';

        platforms = ["fdroid" "github" "google-play"];
        variants = ["debug" "release"];

        buildToolsVersion = "35.0.0";
        platformVersion = "36";
        systemImageType = "default";

        src = ./.;
        buildInputs = [pkgs.gradle androidPkgs.androidsdk];

        ANDROID_HOME = "${androidPkgs.androidsdk}/libexec/android-sdk";
        GRADLE_OPTS = "-Dorg.gradle.project.android.aapt2FromMavenOverride=${ANDROID_HOME}/build-tools/${buildToolsVersion}/aapt2";

        androidPkgs = composeAndroidPackages {
          platformVersions = [platformVersion];
          systemImageTypes = [systemImageType];
          abiVersions = ["arm64-v8a" "x86_64"];
          buildToolsVersions = [buildToolsVersion];
          includeExtras = ["extras;google;auto"];
        };
      in {
        _module.args.pkgs = import inputs.nixpkgs {
          inherit system;

          config = {
            allowUnfree = true;
            android_sdk.accept_license = true;
          };
        };

        packages = listToAttrs (concatMap (platform:
            concatMap (
              variant: let
                name = "read-you-${platform}-${variant}";
                outputDir = append (append ./app/build/outputs/apk (toCamelCase platform)) (toCamelCase variant);
                outputMetadata = fromJSON (readFile (append outputDir "output-metadata.json"));
                outputFile = append outputDir (head outputMetadata.elements).outputFile;
              in (map (pkg: nameValuePair pkg.name pkg) [
                (linkFile "${name}-local.apk" {} outputFile)
                (emulateApp {
                  inherit platformVersion systemImageType;
                  name = "${name}-local-emulator";
                  abiVersion = "x86_64";
                  app = self'.packages."${name}-local.apk";
                  package = "me.ash.reader";
                  activity = ".infrastructure.android.MainActivity";
                })
              ])
            )
            variants)
          platforms);

        devShells.default = mkDerivation {
          name = "read-you-shell";
          inherit src buildInputs ANDROID_HOME GRADLE_OPTS;
        };
      };
    };
}
