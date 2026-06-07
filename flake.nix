{
  description = "Development shell for the plain Talos/Kubernetes home-server repository.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs {
            inherit system;
          };

          lib = pkgs.lib;
          optionalPackage = name:
            lib.optional (builtins.hasAttr name pkgs) (builtins.getAttr name pkgs);

          pixieCliSources = {
            x86_64-linux = {
              url = "https://storage.googleapis.com/pixie-dev-public/cli/0.8.8/cli_linux_amd64";
              hash = "sha256-EEJd0MPKi8CrdrLk4sL1J8lGC1vCTS8M1zyObKbRyE8=";
            };
            x86_64-darwin = {
              url = "https://storage.googleapis.com/pixie-dev-public/cli/0.8.8/cli_darwin_universal";
              hash = "sha256-V597ZnIEowrHrqzZSA3DTjXLsnZN+cpYvVZ+487tgLY=";
            };
            aarch64-darwin = {
              url = "https://storage.googleapis.com/pixie-dev-public/cli/0.8.8/cli_darwin_universal";
              hash = "sha256-V597ZnIEowrHrqzZSA3DTjXLsnZN+cpYvVZ+487tgLY=";
            };
          };

          pixieCli =
            if builtins.hasAttr system pixieCliSources then
              let
                source = builtins.getAttr system pixieCliSources;
              in
              pkgs.stdenvNoCC.mkDerivation {
                pname = "pixie-cli";
                version = "0.8.8";

                src = pkgs.fetchurl source;
                dontUnpack = true;

                installPhase = ''
                  runHook preInstall
                  install -Dm755 "$src" "$out/bin/px"
                  runHook postInstall
                '';

                meta = {
                  description = "Pixie CLI for managing and querying Pixie Vizier";
                  homepage = "https://docs.px.dev/installing-pixie/install-schemes/cli/";
                  license = lib.licenses.asl20;
                  mainProgram = "px";
                  platforms = builtins.attrNames pixieCliSources;
                };
              }
            else
              null;

          python = pkgs.python3.withPackages (ps: [
            ps.pyyaml
          ]);

          baseTools = with pkgs; [
            bashInteractive
            coreutils
            curl
            findutils
            gawk
            git
            gnugrep
            gnused
            gnutar
            gzip
            jq
            openssh
            openssl
            perl
            ripgrep
            rsync
            unzip
            wget
            zip
          ];

          kubernetesTools = with pkgs; [
            kubectl
            kubernetes-helm
            kustomize
            talosctl
          ];

          cloudflareTools =
            optionalPackage "cloudflared"
            ++ optionalPackage "wrangler";

          gitopsTools =
            optionalPackage "fluxcd";

          pixieTools =
            lib.optional (pixieCli != null) pixieCli;

          ciTools = [
            pkgs.gh
            pkgs.shellcheck
            pkgs.shfmt
            pkgs.yq-go
            python
          ];

          optionalClusterTools =
            optionalPackage "kubectx"
            ++ optionalPackage "kubectl-neat"
            ++ optionalPackage "kubeconform"
            ++ optionalPackage "stern";
        in
        {
          default = pkgs.mkShell {
            packages =
              baseTools
              ++ kubernetesTools
              ++ cloudflareTools
              ++ gitopsTools
              ++ pixieTools
              ++ ciTools
              ++ optionalClusterTools;

            shellHook = ''
              export PATH="$PWD/home-server/scripts:$PATH"

              if [ -f "$PWD/.local/plain-talos-rebuild/kube/kubeconfig" ]; then
                export KUBECONFIG="$PWD/.local/plain-talos-rebuild/kube/kubeconfig"
              elif [ -f "$PWD/kubeconfig" ]; then
                export KUBECONFIG="$PWD/kubeconfig"
              fi

              if [ -f "$PWD/.local/plain-talos-rebuild/talosconfig" ]; then
                export TALOSCONFIG="$PWD/.local/plain-talos-rebuild/talosconfig"
              elif [ -f "$PWD/talosconfig" ]; then
                export TALOSCONFIG="$PWD/talosconfig"
              fi

              echo "my-cozystack dev shell"
              echo "  KUBECONFIG=''${KUBECONFIG:-unset}"
              echo "  TALOSCONFIG=''${TALOSCONFIG:-unset}"
              echo
              echo "Common commands:"
              echo "  kubectl get nodes"
              echo "  kubectl -n rook-ceph get cephcluster"
              echo "  talosctl --nodes 192.168.11.10 version"
              echo "  flux check --pre"
              echo "  wrangler whoami"
              echo "  px version"
            '';
          };
        });
    };
}
