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
#   - Change the web app's build-time URLs. The web image has 192.168.1.86 built in
#     (NEXT_PUBLIC_* values). Only the original IP works with the published image.
#     A different IP needs the web image rebuilt from source.
#   - Import the app into ZimaOS. Do that by hand with the file it writes.
#   - Pull the AI model. Run the ollama command it prints once the app is running.

param(
    [Parameter(Mandatory = $true)][string]$ZimaUser,
    [Parameter(Mandatory = $true)][string]$NasIp,
    [string]$RemoteDir = "/DATA/AppData/opencut-ai",
    [string]$OriginalIp = "192.168.1.86"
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

# 1. Write copies with this NAS's IP.
$composeSrc = Join-Path $here "zimaos-compose.yml"
$nginxSrc   = Join-Path $here "nginx.conf"
$composeOut = Join-Path $here "zimaos-compose.$NasIp.yml"
$nginxOut   = Join-Path $here "nginx.$NasIp.conf"

if ($NasIp -ne $OriginalIp) {
    Write-Host "Note: $NasIp differs from $OriginalIp. The web app's URLs are still set to $OriginalIp (see the header)."
}
[IO.File]::WriteAllText($composeOut, ([IO.File]::ReadAllText($composeSrc)).Replace($OriginalIp, $NasIp), $utf8)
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
Write-Host "  3. After the app is running, pull the AI model on the NAS:"
Write-Host "       ssh $target `"docker exec `$(docker ps -qf name=ollama) ollama pull llama3.2:1b`""
Write-Host "  4. Open https://${NasIp}:3443 in Chrome."
