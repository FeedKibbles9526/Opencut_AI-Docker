# setup-opencut-ai.ps1
# Prepares a ZimaOS NAS to run OpenCut-AI from the GitHub repo files.
# Run it on the PC from the folder that holds this script.
#
# Example:
#   powershell -ExecutionPolicy Bypass -File .\setup-opencut-ai.ps1 -ZimaUser zimaos -NasIp 192.168.1.86
#
# What it does:
#   1. Writes a copy of zimaos-compose.yml and nginx.conf that use -NasIp.
#   2. Copies them to the NAS, into $RemoteDir.
#   3. Creates a self-signed certificate for -NasIp on the NAS (only if none exists).
#   4. Copies the certificate to this folder as opencut-cert.pem and prints the
#      command that makes this PC trust it.
#
# What it does NOT do:
#   - Build the web image. The web app has its addresses built in, so a different
#     IP needs its own image. Run the "Build web image" workflow on GitHub with that
#     IP first; this script then points the compose file at that image.
#   - Import the app into ZimaOS. Do that by hand with the file it writes.
#   - Pull the AI model. That needs the app running in ZimaOS, so run the script
#     again with -PullModel after the import (see the steps it prints at the end).

param(
    [Parameter(Mandatory = $true)][string]$ZimaUser,
    [Parameter(Mandatory = $true)][string]$NasIp,
    [string]$RemoteDir = "/DATA/AppData/opencut-ai",
    [string]$OriginalIp = "192.168.1.86",
    [switch]$PullModel
)

$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)
$target = "$ZimaUser@$NasIp"

function Invoke-Checked {
    param([scriptblock]$Command, [string]$What)
    & $Command
    if ($LASTEXITCODE -ne 0) { throw "$What failed (exit code $LASTEXITCODE)." }
}

# Model-only mode: run this after the app is running in ZimaOS.
# The Ollama container doesn't exist until ZimaOS imports the app, so this waits for it.
if ($PullModel) {
    Write-Host "Waiting for the Ollama container on $NasIp (up to 10 minutes)..."
    $name = ""
    for ($i = 0; $i -lt 60 -and -not $name; $i++) {
        $name = (ssh $target "docker ps --filter 'name=ollama' --format '{{.Names}}' | head -n 1").Trim()
        if (-not $name) { Start-Sleep -Seconds 10 }
    }
    if (-not $name) { throw "No running Ollama container found. Import the app in ZimaOS first, then run this again." }
    Write-Host "Found container $name. Pulling llama3.2:1b (about 1.3 GB, this can take a while)..."
    Invoke-Checked { ssh $target "docker exec $name ollama pull llama3.2:1b" } "Pulling llama3.2:1b"
    Write-Host "Model llama3.2:1b is ready."
    exit 0
}

# 1. Write copies with this NAS's IP.
$composeSrc = Join-Path $here "zimaos-compose.yml"
$nginxSrc   = Join-Path $here "nginx.conf"
$composeOut = Join-Path $here "zimaos-compose.$NasIp.yml"
$nginxOut   = Join-Path $here "nginx.$NasIp.conf"

$webTag = "latest"
if ($NasIp -ne $OriginalIp) {
    # A different address needs the web image built for it (see .github/workflows/build-web-image.yml).
    $webTag = "ip-" + $NasIp.Replace(".", "-")
    Write-Host "Using web image tag $webTag. Run the 'Build web image' workflow on GitHub with nas_ip = $NasIp first, and wait for it to finish."
}
$composeText = ([IO.File]::ReadAllText($composeSrc)).Replace($OriginalIp, $NasIp).Replace("opencut-ai-web:latest", "opencut-ai-web:$webTag")
[IO.File]::WriteAllText($composeOut, $composeText, $utf8)
[IO.File]::WriteAllText($nginxOut,   ([IO.File]::ReadAllText($nginxSrc)).Replace($OriginalIp, $NasIp), $utf8)
Write-Host "Wrote $composeOut and $nginxOut"

# 2. Copy to the NAS.
Invoke-Checked { ssh $target "mkdir -p $RemoteDir/certs" } "Creating $RemoteDir on the NAS"
Invoke-Checked { scp $composeOut "${target}:$RemoteDir/zimaos-compose.yml" } "Copying the compose file"
Invoke-Checked { scp $nginxOut "${target}:$RemoteDir/nginx.conf" } "Copying nginx.conf"

# 3. Create the certificate on the NAS if it doesn't exist yet.
$certCmd = "test -f $RemoteDir/certs/cert.pem || docker run --rm -v $RemoteDir/certs:/certs alpine sh -c 'apk add --no-cache openssl >/dev/null && openssl req -x509 -newkey rsa:2048 -nodes -keyout /certs/key.pem -out /certs/cert.pem -days 3650 -subj /CN=$NasIp -addext subjectAltName=IP:$NasIp'"
Invoke-Checked { ssh $target $certCmd } "Creating the certificate"

# 4. Copy the certificate to this PC's folder.
Invoke-Checked { scp "${target}:$RemoteDir/certs/cert.pem" (Join-Path $here "opencut-cert.pem") } "Copying the certificate"

Write-Host ""
Write-Host "Done. Next steps:"
Write-Host "  1. Trust the certificate on this PC (run in PowerShell, one time):"
Write-Host "       certutil -user -addstore Root `"$(Join-Path $here 'opencut-cert.pem')`""
Write-Host "  2. In ZimaOS, import this file as a custom app:"
Write-Host "       $composeOut"
Write-Host "  3. Once the app is running in ZimaOS, pull the AI model (waits for Ollama if needed):"
Write-Host "       powershell -ExecutionPolicy Bypass -File .\setup-opencut-ai.ps1 -ZimaUser $ZimaUser -NasIp $NasIp -PullModel"
Write-Host "  4. Open https://${NasIp}:3443 in Chrome."
