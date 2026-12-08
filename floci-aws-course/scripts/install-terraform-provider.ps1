# Installs the Terraform AWS provider into Terraform's local plugin folder, downloading over IPv4.
#
# Why: on some networks the IPv6 connection to HashiCorp is cut ("An existing connection was forcibly
# closed by the remote host" / "connection reset" during `terraform init`). Terraform does not retry over
# IPv4, but curl.exe can be told to use IPv4 (-4). Once the provider is in the folder below, Terraform
# uses it automatically and plain `terraform init` works in every lab, with no extra options.
#
# Usage, from the repo root (run once per laptop):  .\scripts\install-terraform-provider.ps1
# Works in Windows PowerShell 5.1. Needs curl.exe, which is built into Windows 10 and 11.
param(
  [string] $Version = "6.74.0"
)
$ErrorActionPreference = "Stop"

$name = "terraform-provider-aws_${Version}_windows_amd64.zip"
$base = "https://releases.hashicorp.com/terraform-provider-aws/$Version"
# Terraform's "implied local mirror" folder on Windows: %APPDATA%\terraform.d\plugins\<host>\<namespace>\<type>\<version>\<os_arch>
$target = Join-Path $env:APPDATA "terraform.d\plugins\registry.terraform.io\hashicorp\aws\$Version\windows_amd64"

if (Test-Path (Join-Path $target "terraform-provider-aws_v${Version}_x5.exe")) {
  Write-Host "  [OK]   AWS provider $Version is already installed in $target" -ForegroundColor Green
  exit 0
}

$tmp = Join-Path $env:TEMP "tf-provider-download-$Version"
New-Item -ItemType Directory -Force $tmp | Out-Null

Write-Host "Downloading $name over IPv4 (about 170 MB, this can take a few minutes)..."
curl.exe -4 -fL --retry 3 -o (Join-Path $tmp $name) "$base/$name"
if ($LASTEXITCODE -ne 0) { Write-Host "  [FAIL] download failed (curl exit $LASTEXITCODE)" -ForegroundColor Red; exit 1 }

curl.exe -4 -fsSL -o (Join-Path $tmp "SHA256SUMS") "$base/terraform-provider-aws_${Version}_SHA256SUMS"
if ($LASTEXITCODE -ne 0) { Write-Host "  [FAIL] could not download the checksum file" -ForegroundColor Red; exit 1 }

# Check the download is exactly the file HashiCorp published.
$line = Select-String -Path (Join-Path $tmp "SHA256SUMS") -Pattern ([regex]::Escape($name)) | Select-Object -First 1
$expected = ($line.Line -split '\s+')[0].ToLower()
$actual = (Get-FileHash (Join-Path $tmp $name) -Algorithm SHA256).Hash.ToLower()
if ($expected -ne $actual) {
  Write-Host "  [FAIL] checksum mismatch: expected $expected, got $actual. Delete $tmp and try again." -ForegroundColor Red
  exit 1
}
Write-Host "  [OK]   SHA256 matches HashiCorp's published checksum" -ForegroundColor Green

New-Item -ItemType Directory -Force $target | Out-Null
Expand-Archive -Path (Join-Path $tmp $name) -DestinationPath $target -Force
Remove-Item -Recurse -Force $tmp

Write-Host "  [OK]   installed AWS provider $Version in $target" -ForegroundColor Green
Write-Host "Now run 'terraform init' in any lab folder."
