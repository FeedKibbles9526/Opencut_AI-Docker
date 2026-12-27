# OpenCut-AI on ZimaOS

Installs OpenCut-AI (MIT, Copyright 2025 OpenCut-AI) on a ZimaOS NAS, with all of its AI services, and adds an icon to the ZimaOS dashboard.

ZimaOS's app import can't build images, so the installer builds them on the NAS first. After that, the app is imported from `zimaos-compose.yml`.

## What you need

- A ZimaOS NAS with SSH enabled. About 14 GB RAM and 30 GB free disk.
- Docker Compose and Buildx installed for the `zimaos` user in `/tmp/dc` (see *Docker on ZimaOS* below).
- A Windows PC with PowerShell and Chrome, on the same network as the NAS.
- The OpenCut-AI source as a zip, for example `OpenCut-AI-main.zip` from its GitHub repository.

## 1. Install (on your PC)

```powershell
powershell -ExecutionPolicy Bypass -File .\install-opencut-ai.ps1 -ZimaUser zimaos -ZimaHost <NAS-IP>
```

The script extracts the zip, copies the project to the NAS, builds the images one at a time, starts the stack, and creates an HTTPS certificate for the NAS. It asks for the SSH password several times. The first build takes a long time.

When it finishes, it prints a `certutil` command. Run it once on your PC and click **Yes** on the Windows prompt. Then restart Chrome and open `https://<NAS-IP>:3443`.

## 2. Add the app to ZimaOS

Once the installer has finished, import the app so it gets a dashboard icon:

1. On the NAS, stop the installer's stack. This keeps the data volumes.
   ```powershell
   ssh zimaos@<NAS-IP> "cd /DATA/AppData/opencut-ai && DOCKER_CONFIG=/tmp/dc docker compose down"
   ```
2. Copy `zimaos-compose.yml` to the NAS.
   ```powershell
   scp .\zimaos-compose.yml zimaos@<NAS-IP>:/DATA/AppData/opencut-ai/zimaos-compose.yml
   ```
3. In ZimaOS, open the App Store, choose the custom install or import option, and load `zimaos-compose.yml`. Start the app from its icon, which opens `https://<NAS-IP>:3443`.

Edit the IP address in `zimaos-compose.yml` (`192.168.1.86`) to match your NAS before importing.

## Files

| File | Purpose |
|---|---|
| `install-opencut-ai.ps1` | Builds and starts the stack on the NAS from your PC |
| `docker-compose.nas.yml` | Full build-from-source stack used by the installer |
| `zimaos-compose.yml` | ZimaOS app definition that uses the built images |
| `nginx.conf` | HTTPS proxy in front of the web app, port 3443 |
| `LICENSE` | MIT license from the original OpenCut-AI project |

## Services

| Service | Purpose |
|---|---|
| `web` | The OpenCut editor |
| `ai-backend` | Routes AI requests to the local LLM and the other services |
| `ollama` | Local LLM server (`llama3.2:1b` by default) |
| `whisper-service` | Speech-to-text for captions |
| `clip-service` | Image and video search |
| `face-service` | Face detection |
| `db`, `redis`, `serverless-redis-http` | Storage for the web app |
| `tls-proxy` | HTTPS on port 3443 |

## Not included

Translation, text-to-speech, speaker identification, AI image generation, and the TurboQuant model were removed to fit a small NAS. The web app shows errors for those features.

## Docker on ZimaOS

The `zimaos` user can't write to its home folder, so the installer uses Docker's config in `/tmp/dc`. Install the Compose and Buildx plugins there. `/tmp` is cleared on reboot, so reinstall them after a restart. The `zimaos` user also needs access to the Docker socket.

## Security

The sample `BETTER_AUTH_SECRET` and database password in the compose files are placeholders. Change them before exposing the app beyond your own network.
