# Dev Build

One Pod on the optional worker `talos-hyperv-a6` that builds and tests development
projects, so that the PC does not have to. The PC sends changed files with `rsync`
and runs commands with `kubectl exec`; nothing listens on the network.

- It holds only copies and caches. Deleting the Pod or draining the node loses them,
  and the next build starts from nothing.
- The Nix sandbox is off. Use its results to check code, not to ship programs.
- While the node is off, the Pod stays assigned to it and continues afterwards.
