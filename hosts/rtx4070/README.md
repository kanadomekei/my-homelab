# RTX 4070 Ubuntu Inference Host

Local LLM service on the Ubuntu workstation (`192.168.11.16`, GeForce RTX 4070
12 GiB). It runs in rootless Podman 6 as systemd user services, described by the
Quadlet files in `quadlet/`. The engine that writes the chat's answers runs on
the PC itself (`systemd/llm-engine.service`). None of it needs the cluster.

Design: `docs/reference/local-llm.md`.

| Service | Address | Role |
| --- | --- | --- |
| `open-webui` | `127.0.0.1:3000` | Chat, documents, web search |
| `llm-engine` | `:8090`, only from this PC | [Skiff](https://github.com/kanadomekei/skiff): answers for Open WebUI and OpenCode (`ENGINE_API_KEY`) |
| `searxng` | internal only | Web search backend |
| `nvidia-gpu-exporter` | `:9835` | GPU metrics for Prometheus |

## Engine

`llm-engine` runs Skiff, which was called homelab-llm-engine; the folders keep that
name. It has its own copy in `~/.local/share/homelab-llm-engine`, so
work in `~/prod/homelab-llm-engine` does not reach the chat. It loads a model when
a question comes and unloads it after 10 idle minutes.

| Task | Command |
| --- | --- |
| Logs | `journalctl --user -u llm-engine -f` |
| Free the GPU at once | `systemctl --user restart llm-engine` |
| Update | `git -C ~/.local/share/homelab-llm-engine pull`, then restart |

A new PC needs that copy first: clone it, then run `pixi install`, `pixi run models
/var/lib/llama-models`, and `pixi run prepare <model>` there.

## Models

GGUF files live in `/var/lib/llama-models`. Skiff offers those that it can run and
that were prepared with `pixi run prepare <model>`. One is loaded at a time.

There is no embedding model. Open WebUI puts the whole text of a document into the
question, so a conversation with its documents must fit in 32,768 tokens.

## Setup

1. Give `192.168.11.16` a static DHCP reservation, and keep Ollama off so it
   does not compete for VRAM: `sudo systemctl disable --now ollama`.
2. Put the GGUF files in `/var/lib/llama-models`.
3. Create `.env`, then replace each token with `openssl rand -hex 32` output:

   ```bash
   cp .env.example .env && chmod 600 .env
   ```

4. Keep the CDI spec in `/etc/cdi`. By default it is in `/var/run/cdi`, which is
   empty at boot, so the GPU containers could start before it exists:

   ```bash
   sudo mkdir -p /etc/cdi && echo 'NVIDIA_CTK_CDI_OUTPUT_FILE_PATH=/etc/cdi/nvidia.yaml' | sudo tee -a /etc/nvidia-container-toolkit/nvidia-cdi-refresh.env && sudo systemctl restart nvidia-cdi-refresh.service
   ```

5. Install Podman 6 next to Ubuntu's older Podman. The commit is the one of the
   `nixpkgs-cf` input in `flake.lock`:

   ```bash
   mkdir -p ~/.local/opt && nix build github:NixOS/nixpkgs/0e38b80e89954d74990f056730ca713b6d95cdd6#podman -o ~/.local/opt/podman
   ```

   `root-setup.sh` lets this build create user namespaces (AppArmor) and makes
   systemd use its Quadlet. `sudo ./root-setup.sh undo` reverts it:

   ```bash
   sudo ./root-setup.sh
   ```

   Let the services run without a login session:

   ```bash
   sudo loginctl enable-linger "$USER"
   ```

6. Store the tokens, register the Quadlet files, and start the services. The
   images are about 4.3 GB:

   ```bash
   ./install.sh
   ```

7. Publish it to the tailnet over HTTPS. This persists across reboots:

   ```bash
   sudo tailscale serve --bg --https=443 http://127.0.0.1:3000
   ```

8. Open the chat UI and create the first account at once. It becomes the admin,
   and sign-up is closed afterwards.

## Verify

```bash
systemctl --user status llm-engine open-webui searxng nvidia-gpu-exporter
curl -sS -H "Authorization: Bearer $(cat ~/.config/homelab-llm-engine.key)" \
  http://127.0.0.1:8090/v1/models | jq -r '.data[].id'
```

## Operate

`./podman` is Podman 6 with this stack's storage. The `podman` in PATH is
Ubuntu's version and does not show these containers.

| Task | Command |
| --- | --- |
| Logs | `journalctl --user -u open-webui -f` |
| Restart | `systemctl --user restart open-webui` |
| Apply a changed Quadlet file | `systemctl --user daemon-reload`, then restart |
| Apply a changed `.env` | `./sync-secrets.sh`, then restart |
| Stop until the next boot | `systemctl --user stop open-webui` |

To update an image, change its digest in the Quadlet file, then reload and
restart. The digest must come from the registry: `docker save` changes it.

To update Podman, build the new version, change `P=` in `root-setup.sh`, then run
`root-setup.sh` and `install.sh` again. The AppArmor profile names the exact
build, so without this step the containers do not start.

## Backup

`open-webui-backup.timer` runs `backup.sh` every day at 04:30, or after the next
boot if the PC was off. It saves chats, users, and uploads to
`~/backups/open-webui` and keeps 30 files. The model cache is left out.

The files are on the same disk as the data. `offsite-backup.timer` copies the newest one
to R2, encrypted; see `docs/reference/backup.md`. They hold private chats and password hashes: keep them out of Git.

| Task | Command |
| --- | --- |
| Back up now | `systemctl --user start open-webui-backup` |
| Check the last run | `systemctl --user status open-webui-backup` |
| Restore | `./restore.sh ~/backups/open-webui/<file>` |

The restore moves the current data to `before-restore-<time>/` in the volume. On a
new PC, run `install.sh` and wait for the chat page before restoring. Keep `.env`
too: a new `WEBUI_SECRET_KEY` signs everyone out.

## Cluster backups

This PC also saves the etcd (04:45) and Vault (04:50) of the `home-cloud` cluster
every day. The scripts need `talosctl`, `kubectl`, `jq`, `zstd`, and the files in
`.local`. See `docs/reference/backup.md`.

## Clients

Only programs on this PC can use the API:

- Base URL: `http://127.0.0.1:8090/v1`
- API key: `ENGINE_API_KEY`
- Model: a name from `/v1/models`, or a part of it
