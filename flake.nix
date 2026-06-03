{
  description = "Development shell for the my-cozystack home-server GitOps repository.";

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

          gitOpsTools = with pkgs; [
            argocd
            fluxcd
            kubectl
            kubernetes-helm
            kustomize
          ];

          secretTools = with pkgs; [
            age
            sops
          ];

          imageTools = with pkgs; [
            awscli2
            docker-client
            qemu
          ];

          ciTools = [
            pkgs.gh
            pkgs.shellcheck
            pkgs.shfmt
            pkgs.yq-go
            python
          ];

          optionalClusterTools =
            optionalPackage "cloudflared"
            ++ optionalPackage "kubectx"
            ++ optionalPackage "kubectl-neat"
            ++ optionalPackage "kubeconform"
            ++ optionalPackage "kubevirt"
            ++ optionalPackage "stern"
            ++ optionalPackage "tailscale"
            ++ optionalPackage "talosctl"
            ++ optionalPackage "velero"
            ++ optionalPackage "virtctl";
        in
        {
          default = pkgs.mkShell {
            packages =
              baseTools
              ++ gitOpsTools
              ++ secretTools
              ++ imageTools
              ++ ciTools
              ++ optionalClusterTools;

            shellHook = ''
              export PATH="$PWD/home-server/scripts:$PATH"

              if [ -f "$PWD/kubeconfig" ]; then
                export KUBECONFIG="$PWD/kubeconfig"
              fi

              if [ -f "$PWD/talosconfig" ]; then
                export TALOSCONFIG="$PWD/talosconfig"
              fi

              if [ -f "$HOME/.config/sops/age/keys.txt" ]; then
                export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
              fi

              echo "my-cozystack dev shell"
              echo "  KUBECONFIG=''${KUBECONFIG:-unset}"
              echo "  TALOSCONFIG=''${TALOSCONFIG:-unset}"
              echo "  SOPS_AGE_KEY_FILE=''${SOPS_AGE_KEY_FILE:-unset}"
              echo
              echo "Common commands:"
              echo "  kubectl get nodes"
              echo "  flux get kustomizations -A"
              echo "  argocd app list"
              echo "  gh workflow list"
            '';
          };
        });
    };
}
