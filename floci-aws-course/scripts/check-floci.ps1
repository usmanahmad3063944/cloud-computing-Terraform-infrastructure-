# Health check for the local Floci emulator. Works in Windows PowerShell 5.1 and PowerShell 7.
# Usage, from the repo root:  .\scripts\check-floci.ps1
$ErrorActionPreference = "Stop"

# Always talk to Floci with the dummy "floci" profile, never real AWS.
if (-not $env:AWS_PROFILE)      { $env:AWS_PROFILE = "floci" }
if (-not $env:AWS_ENDPOINT_URL) { $env:AWS_ENDPOINT_URL = "http://localhost:4566" }

function Pass($msg) { Write-Host "  [OK]   $msg" -ForegroundColor Green }
function Stop-Check($msg) { Write-Host "  [FAIL] $msg" -ForegroundColor Red; exit 1 }

Write-Host "Checking Floci at $env:AWS_ENDPOINT_URL (profile $env:AWS_PROFILE)"

$names = docker ps --format "{{.Names}}"
if ($names -contains "floci") { Pass "floci container is running" }
else { Stop-Check "floci container not running (cd floci; docker compose up -d)" }

try { $health = Invoke-RestMethod -Uri "$env:AWS_ENDPOINT_URL/_floci/health" -TimeoutSec 10 }
catch { Stop-Check "health endpoint did not respond: $($_.Exception.Message)" }
$count = @($health.services.PSObject.Properties).Count
Pass "health endpoint: version $($health.version), $count services"

$acct = aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0) { Stop-Check "sts get-caller-identity failed" }
Pass "STS identity: account $acct"

$vpc = aws ec2 describe-vpcs --filters Name=is-default,Values=true --query "Vpcs[0].VpcId" --output text
if ($LASTEXITCODE -ne 0 -or $vpc -eq "None") { Stop-Check "no default VPC found" }
Pass "default VPC: $vpc"

Write-Host "All checks passed."
