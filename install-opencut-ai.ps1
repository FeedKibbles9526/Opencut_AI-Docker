<#
.SYNOPSIS
  Installs OpenCut-AI, with all AI services, on a ZimaOS NAS over SSH.

.DESCRIPTION
  ZimaOS's app import can't build images, so this script builds them on the NAS.
  It extracts OpenCut-AI-main.zip on this PC, copies the project to the NAS, builds
  the images one service at a time, and starts the stack behind an HTTPS proxy on
  port 3443. It also creates a local certificate on the NAS if there isn't one, and
  copies it to this PC so Chrome can trust it.

  Needs about 14 GB RAM and 30 GB free disk on the NAS.
  Requires docker-compose.nas.yml and nginx.conf next to this script.

.EXAMPLE
  .\install-opencut-ai.ps1 -ZimaUser zimaos -ZimaHost 192.168.1.86
#>
param(
  [Parameter(Mandatory)] [string]$ZimaUser,
  [Parameter(Mandatory)] [string]$ZimaHost,
  [string]$ZipPath = "$env:USERPROFILE\Downloads\OpenCut-AI-main.zip",
  [string]$RemoteDir = '/DATA/AppData/opencut-ai'
)

$ErrorActionPreference = 'Stop'
$target = "$ZimaUser@$ZimaHost"
# The zimaos user can't write to its home folder, so Docker uses /tmp/dc, where the
# Compose and Buildx plugins were installed by hand.
$dockerEnv = 'DOCKER_CONFIG=/tmp/dc'

if (-not (Test-Path -LiteralPath $ZipPath)) { throw "Zip not found: $ZipPath" }
foreach ($f in 'docker-compose.nas.yml', 'nginx.conf') {
  if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f))) { throw "$f not found next to this script." }
}

# 1. Extract to a new empty folder on this PC.
$work = Join-Path $env:TEMP ('opencut-ai-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
Expand-Archive -LiteralPath $ZipPath -DestinationPath $work
$src = Join-Path $work 'OpenCut-AI-main'
if (-not (Test-Path -LiteralPath (Join-Path $src 'docker-compose.yml'))) {
  throw 'docker-compose.yml not found inside the zip.'
}

# Replace the project's compose file and add the HTTPS proxy config.
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'docker-compose.nas.yml') -Destination (Join-Path $src 'docker-compose.yml') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'nginx.conf') -Destination (Join-Path $src 'nginx.conf') -Force

# The web build type-checks every .ts file, including a dev-only font generator
# that imports @napi-rs/canvas. The Dockerfile removes that package, so the build
# fails. The generator isn't needed at runtime, so delete it in this temporary copy.
$webDockerfile = Join-Path $src 'apps\web\Dockerfile'
$dockerfileText = Get-Content -LiteralPath $webDockerfile -Raw
$patched = $dockerfileText -replace '(?m)^(\s*)bun run build', '$1rm -f scripts/generate-font-sprites.ts && bun run build'
if ($patched -eq $dockerfileText) { throw 'Could not patch apps/web/Dockerfile: build line not found.' }
Set-Content -LiteralPath $webDockerfile -Value $patched -NoNewline -Encoding utf8

# The Python services download multi-hundred-MB CUDA packages with uv, whose default
# 30 s timeout is too short on a home network. Raise it in every Dockerfile in this
# temporary copy by adding an ENV line after each FROM line.
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
Get-ChildItem -LiteralPath $src -Recurse -Filter 'Dockerfile' | Where-Object { $_.FullName -notmatch 'node_modules' } | ForEach-Object {
  $text = [IO.File]::ReadAllText($_.FullName)
  $new = $text -replace '(?m)^(FROM [^\r\n]*)$', "`$1`nENV UV_HTTP_TIMEOUT=300"
  [IO.File]::WriteAllText($_.FullName, $new, $utf8NoBom)
}

# 2. Pack the project, leaving out node_modules and .git.
$archive = Join-Path $work 'opencut-ai.tar.gz'
tar -czf $archive --exclude=node_modules --exclude=.git -C $src .
if ($LASTEXITCODE -ne 0) { throw 'Packing the project failed.' }

# 3. Check that Docker Compose works on the NAS before uploading anything.
ssh $target "$dockerEnv docker compose version"
if ($LASTEXITCODE -ne 0) {
  throw "Docker Compose is not usable on $ZimaHost. Check that /tmp/dc/cli-plugins/docker-compose exists."
}

# 4. Upload and unpack. The tar replaces the project files but leaves certs/ alone.
ssh $target "mkdir -p $RemoteDir"
if ($LASTEXITCODE -ne 0) { throw "Could not create $RemoteDir on the NAS (permission?)." }
scp $archive "${target}:${RemoteDir}/opencut-ai.tar.gz"
if ($LASTEXITCODE -ne 0) { throw 'Upload failed.' }
ssh $target "cd $RemoteDir && tar -xzf opencut-ai.tar.gz && rm opencut-ai.tar.gz"
if ($LASTEXITCODE -ne 0) { throw 'Unpacking on the NAS failed.' }

# 5. Create the HTTPS certificate on the NAS if there isn't one yet. It is an RSA
# certificate for this NAS's IP address. Windows couldn't complete TLS with Caddy's
# built-in certificates, so this one is made with OpenSSL instead.
ssh $target "mkdir -p $RemoteDir/certs && if [ ! -f $RemoteDir/certs/cert.pem ]; then $dockerEnv docker run --rm -v $RemoteDir/certs:/certs alpine sh -c 'apk add --no-cache openssl >/dev/null && openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout /certs/key.pem -out /certs/cert.pem -subj /CN=$ZimaHost -addext subjectAltName=IP:$ZimaHost'; fi"
if ($LASTEXITCODE -ne 0) { throw 'Creating the HTTPS certificate failed.' }

# 6. Build one service at a time. COMPOSE_PARALLEL_LIMIT=1 keeps the large CUDA
# downloads from filling the NAS disk at the same time.
ssh $target "cd $RemoteDir && $dockerEnv COMPOSE_PARALLEL_LIMIT=1 DOCKER_BUILDKIT=1 docker compose build"
if ($LASTEXITCODE -ne 0) { throw 'Build failed. Check the output above.' }

# 7. Start and show status.
ssh $target "cd $RemoteDir && $dockerEnv docker compose up -d"
if ($LASTEXITCODE -ne 0) { throw 'Starting the containers failed. Check the output above.' }
ssh $target "cd $RemoteDir && $dockerEnv docker compose ps"

# 8. Pull the small local LLM into Ollama. A failure here is not fatal.
Write-Host 'Pulling the local LLM (llama3.2:1b) into Ollama...'
ssh $target "cd $RemoteDir && $dockerEnv docker compose exec -T ollama ollama pull llama3.2:1b"
if ($LASTEXITCODE -ne 0) { Write-Host 'Model pull failed. Retry later with: docker compose exec ollama ollama pull llama3.2:1b' -ForegroundColor Yellow }

# 9. Copy the certificate to this PC.
$certPath = Join-Path $PSScriptRoot 'opencut-cert.pem'
scp "${target}:${RemoteDir}/certs/cert.pem" $certPath
if ($LASTEXITCODE -ne 0) { throw 'Downloading the certificate failed.' }

Remove-Item -LiteralPath $work -Recurse -Force

Write-Host ''
Write-Host "Done. The app is running at https://${ZimaHost}:3443" -ForegroundColor Green
Write-Host ''
Write-Host 'One-time step on this PC: trust the certificate so Chrome accepts the HTTPS page.'
Write-Host 'Run this in PowerShell, then click Yes in the Windows security prompt:'
Write-Host "certutil -user -addstore Root `"$certPath`""
Write-Host ''
Write-Host "Then restart Chrome and open https://${ZimaHost}:3443."
