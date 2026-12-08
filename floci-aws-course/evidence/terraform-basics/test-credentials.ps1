# Credential precedence experiments for lab 06a. Each case runs in a clean child shell whose
# shared AWS files are TEMPORARY copies holding only a fake [floci] profile, so the real
# ~/.aws files are never read.
$ErrorActionPreference = 'Continue'
$lab = Resolve-Path "$PSScriptRoot\..\..\labs\terraform-basics\06-credentials\a-env-credentials"
$tmp = Join-Path $env:TEMP 'floci-cred-test'
New-Item -ItemType Directory -Force $tmp | Out-Null
Set-Content "$tmp\credentials" "[floci]`naws_access_key_id = test`naws_secret_access_key = test`n" -Encoding ascii
Set-Content "$tmp\config" "[profile floci]`nregion = us-east-1`n" -Encoding ascii
Set-Content "$tmp\empty" '' -Encoding ascii

$cases = [ordered]@{
  '1 AWS_PROFILE=floci'                    = @{ AWS_PROFILE = 'floci' }
  '2 key env vars test/test'               = @{ AWS_ACCESS_KEY_ID = 'test'; AWS_SECRET_ACCESS_KEY = 'test' }
  '3 key env var 111111111111'             = @{ AWS_ACCESS_KEY_ID = '111111111111'; AWS_SECRET_ACCESS_KEY = 'test' }
  '4 AWS_PROFILE=floci AND key 111111111111' = @{ AWS_PROFILE = 'floci'; AWS_ACCESS_KEY_ID = '111111111111'; AWS_SECRET_ACCESS_KEY = 'test' }
  '5 nothing at all'                       = @{ AWS_SHARED_CREDENTIALS_FILE = "$tmp\empty"; AWS_CONFIG_FILE = "$tmp\empty" }
}
foreach ($name in $cases.Keys) {
  "===== $name"
  $job = Start-Job -ArgumentList $lab, $tmp, $cases[$name] -ScriptBlock {
    param($lab, $tmp, $vars)
    Set-Location $lab
    foreach ($v in 'AWS_PROFILE', 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'AWS_SESSION_TOKEN', 'AWS_ENDPOINT_URL') { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
    $env:AWS_SHARED_CREDENTIALS_FILE = "$tmp\credentials"
    $env:AWS_CONFIG_FILE = "$tmp\config"
    foreach ($k in $vars.Keys) { Set-Item "Env:$k" $vars[$k] }
    terraform plan -no-color 2>&1 | ForEach-Object { "$_" }
  }
  Receive-Job $job -Wait -AutoRemoveJob |
    Select-String 'value\s+=|Error:|not allowed|forbidden|No valid credential|Plan:' |
    Select-Object -First 3 | ForEach-Object { '  ' + $_.Line.Trim() }
}
