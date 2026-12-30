{
  description = "Development shell for the home-cloud platform repository.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Pinned separately so the Cloudflare CLI (`cf`) and the newer Node.js it
    # needs can move without bumping kubectl, talosctl, and the other tools.
    nixpkgs-cf.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { nixpkgs, nixpkgs-cf, ... }:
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

          pkgsCf = import nixpkgs-cf {
            inherit system;
          };

          lib = pkgs.lib;
          optionalPackage = name:
            lib.optional (builtins.hasAttr name pkgs) (builtins.getAttr name pkgs);

          python = pkgs.python3.withPackages (ps: [
            ps.pytest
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
            ++ [ pkgsCf.cf ];

          gitopsTools =
            optionalPackage "fluxcd"
            ++ optionalPackage "crossplane-cli";

          ciTools = [
            pkgs.atlas
            pkgs.gh
            pkgs.gitleaks
            pkgs.kubeconform
            pkgs.go
            pkgs.ko
            pkgs.nodejs_24
            pkgs.pnpm
            pkgs.crane
            pkgs.shellcheck
            pkgs.shfmt
            pkgs.yq-go
            python
          ];

          optionalClusterTools =
            optionalPackage "kubectx"
            ++ optionalPackage "kubectl-neat"
            ++ optionalPackage "stern";

          operationsTools =
            optionalPackage "velero"
            ++ optionalPackage "cilium-cli"
            ++ optionalPackage "ceph"
            ++ optionalPackage "sops"
            ++ optionalPackage "age"
            ++ optionalPackage "vcluster"
            ++ optionalPackage "kubevirt"
            ++ optionalPackage "nixos-generators"
            ++ optionalPackage "qemu";
        in
        {
          # Only what dev/scripts/ci/gitops-preflight.sh offline needs.
          ci = pkgs.mkShell {
            packages = [
              pkgs.git
              pkgs.gitleaks
              pkgs.go
              pkgs.kubeconform
              pkgs.kubectl
              pkgs.kubernetes-helm
              pkgs.shellcheck
              pkgs.shfmt
              python
            ];
          };

          default = pkgs.mkShell {
            packages =
              baseTools
              ++ kubernetesTools
              ++ cloudflareTools
              ++ gitopsTools
              ++ ciTools
              ++ optionalClusterTools
              ++ operationsTools;

            shellHook = ''
              export PATH="$PWD/dev/scripts:$PATH"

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

              echo "my-homelab dev shell"
              echo "  KUBECONFIG=''${KUBECONFIG:-unset}"
              echo "  TALOSCONFIG=''${TALOSCONFIG:-unset}"
              echo
              echo "Common commands:"
              echo "  kubectl get nodes"
              echo "  kubectl -n rook-ceph get cephcluster"
              echo "  talosctl --nodes 192.168.11.10 version"
              echo "  flux check --pre"
              echo "  crossplane version --client"
              echo "  cf auth whoami"
              echo "  velero backup get"
              echo "  cilium status"
              echo "  ceph status"
              echo "  vcluster list"
            '';
          };
        });
    };
}
