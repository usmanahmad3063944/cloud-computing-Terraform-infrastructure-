# Runs one lab: init (offline plugin dir), validate, plan, apply. Logs to evidence\terraform-basics\<lab>.log
param(
  [Parameter(Mandatory)] [string] $Lab,     # e.g. 01-first-project or 06-credentials\b-setup-role
  [switch] $Destroy,
  [string[]] $ExtraArgs = @()
)
$ErrorActionPreference = 'Continue'
$root = Resolve-Path "$PSScriptRoot\..\.."
. "$root\floci\env.ps1" | Out-Null
$dir = Join-Path $root "labs\terraform-basics\$Lab"
$log = Join-Path $PSScriptRoot (($Lab -replace '[\\/]', '_') + ($(if ($Destroy) { '-destroy' } else { '' })) + '.log')
Push-Location $dir
try {
  "== $Lab  $(Get-Date -Format s)" | Tee-Object $log
  if ($Destroy) {
    terraform destroy -auto-approve -no-color @ExtraArgs 2>&1 | Tee-Object $log -Append
  } else {
    terraform init -no-color "-plugin-dir=$env:TEMP\floci-tf-plugins" 2>&1 | Select-Object -Last 3 | Tee-Object $log -Append
    terraform validate -no-color 2>&1 | Tee-Object $log -Append
    terraform plan -no-color "-out=lab.tfplan" @ExtraArgs 2>&1 | Tee-Object $log -Append
    terraform apply -no-color -auto-approve lab.tfplan 2>&1 | Tee-Object $log -Append
  }
  "EXIT $LASTEXITCODE" | Tee-Object $log -Append
} finally { Pop-Location }
