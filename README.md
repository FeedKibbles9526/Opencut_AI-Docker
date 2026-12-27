# OpenCut-AI for Windows and ZimaOS

Runs the OpenCut-AI video editor on your own computer or NAS. The editor opens in Chrome at `https://<address>:3443`. The AI features run locally through Ollama (model `llama3.2:1b`).

Based on OpenCut-AI (MIT, see [LICENSE](LICENSE)). The `source/` folder is the OpenCut-AI source code.

## Windows (Docker Desktop)

1. Install [Docker Desktop](https://www.docker.com/products/docker-desktop/) and start it.
2. Download this repo (green **Code** button → **Download ZIP**, then extract it), or copy `opencut-ai.yml` and `start-opencut.bat` into one folder.
3. Double-click `start-opencut.bat`. It finds this PC's address, starts the stack, and opens the certificate page.
4. Download `opencut-ca.crt` from that page and install it (the page explains how). You only do this once per computer.
5. Open `https://<the address shown>:3443` in Chrome.

The first start downloads the Docker images and the AI model, which can take a long time.

## ZimaOS (NAS)

1. In ZimaOS, import `opencut-ai.yml` as a custom app.
2. Set `HOST_IP` to the NAS's IP address. If the import form has no field for it, change the `HOST_IP` line in `opencut-ai.yml` to the NAS's IP before importing.
3. Once the app is running, open `http://<NAS IP>:3448/install-certificate` on each computer and install the certificate (same steps as above).
4. Open `https://<NAS IP>:3443` in Chrome.

## Notes

- **Each computer trusts the certificate once.** The certificate is made for the address of the machine running the stack. If that address changes, the certificate is remade on the next start, and each computer must install it again.
- **Projects and media are stored in the browser** that opens the editor, not on the server.
- **Change the login secret.** `opencut-ai.yml` has a placeholder `BETTER_AUTH_SECRET`. Set the `BETTER_AUTH_SECRET` environment variable to a long random string before using this on a network you share.
- **Only ports 3443 and 3448 are open.** Everything else stays inside the Docker network.
- `install-opencut-ai.ps1` and `docker-compose.nas.yml` are the older installer, which builds the images on the NAS. You don't need them for the setup above.
