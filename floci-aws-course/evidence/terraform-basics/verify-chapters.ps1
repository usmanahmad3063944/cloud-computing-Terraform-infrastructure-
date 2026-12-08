# Re-checks every "Try it" claim in the chapters. Restores every file it edits.
$ErrorActionPreference = 'Continue'
$root = Resolve-Path "$PSScriptRoot\..\.."
. "$root\floci\env.ps1" | Out-Null
$labs = "$root\labs\terraform-basics"
$plug = "-plugin-dir=$env:TEMP\floci-tf-plugins"
function Step($t) { "`n########## $t" }
function Tf { terraform @args -no-color 2>&1 | ForEach-Object { "$_" } }
function Edit-Temp($file, $from, $to) { $o = Get-Content $file -Raw; ($o.Replace($from, $to)) | Set-Content $file -NoNewline; if ((Get-Content $file -Raw) -eq $o) { "!! edit did not apply: $from" }; return $o }

Step 'ch1: change object content -> update in place'
Set-Location "$labs\01-first-project"; Tf init $plug | Out-Null; Tf apply -auto-approve | Select-Object -Last 1
$o = Edit-Temp main.tf 'Hello from Terraform and Floci!' 'Hello again!'
Tf plan | Select-String 'update in-place|will be|Plan:'
Set-Content main.tf $o -NoNewline
Tf apply -auto-approve | Select-String 'No changes|Apply'

Step 'ch2: fifo_queue = "nope"'
Set-Location "$labs\02-syntax"; Tf init $plug | Out-Null
$o = Edit-Temp main.tf 'fifo_queue                 = false' 'fifo_queue                 = "nope"'
Tf plan | Select-String 'Error|bool|nope' | Select-Object -First 4
Set-Content main.tf $o -NoNewline

Step 'ch3: required_version ~> 1.16.0'
Set-Location "$labs\03-file-structure"; Tf init $plug | Out-Null
$o = Edit-Temp versions.tf '"~> 1.17.0"' '"~> 1.16.0"'
Tf plan | Select-String 'Error|Unsupported' | Select-Object -First 2
Set-Content versions.tf $o -NoNewline
'ch3: move log group to logs.tf'
Tf apply -auto-approve | Select-Object -Last 3
$m = Get-Content main.tf -Raw
$idx = $m.IndexOf('# A CloudWatch log group')
Set-Content logs.tf $m.Substring($idx) -NoNewline; Set-Content main.tf $m.Substring(0, $idx) -NoNewline
Tf plan | Select-String 'No changes|Plan:'
Set-Content main.tf $m -NoNewline; Remove-Item logs.tf
aws s3api get-bucket-versioning --bucket tf-lab03-app-logs

Step 'ch4: data source without the bucket'
Set-Location "$labs\04-resource-and-data"; Tf init $plug | Out-Null
Tf plan | Select-String 'Error' | Select-Object -First 2
aws s3 mb s3://tf-lab04-made-by-cli | Out-Null
Tf apply -auto-approve | Select-Object -Last 1
'ch4: remove dark-mode'
$o = Edit-Temp main.tf '"search", "dark-mode", "export"' '"search", "export"'
Tf plan | Select-String 'will be destroyed|Plan:'
Set-Content main.tf $o -NoNewline

Step 'ch5: remove provider = aws.west'
Set-Location "$labs\05-providers"; Tf init $plug | Out-Null; Tf apply -auto-approve | Select-Object -Last 1
$o = Edit-Temp main.tf "  provider = aws.west`n`n" ''
Tf plan | Select-String 'replaced|forces replacement|Plan:' | Select-Object -First 4
Set-Content main.tf $o -NoNewline

Step 'ch7: environment=test, output by name, send message'
Set-Location "$labs\07-locals-outputs"; Tf init $plug | Out-Null; Tf apply -auto-approve | Select-Object -Last 1
$o = Edit-Temp locals.tf 'environment = "dev"' 'environment = "test"'
Tf plan | Select-String 'must be replaced|Plan:'
Set-Content locals.tf $o -NoNewline
'-- output api_token (by name):'; Tf output api_token
'-- output list line:'; Tf output | Select-String api_token
$url = (terraform output -raw orders_queue_url) -replace 'floci:4566', 'localhost:4566'
aws sqs send-message --queue-url $url --message-body "order 1" --query MessageId
aws sqs get-queue-attributes --queue-url $url --attribute-names ApproximateNumberOfMessages --query Attributes

Step 'ch8: stale saved plan'
Set-Location "$labs\08-commands"; Tf init $plug | Out-Null
Tf plan "-out=lab.tfplan" | Select-String 'Plan:'
Tf apply -auto-approve | Select-Object -Last 1
Tf apply lab.tfplan | Select-String 'Error|stale' | Select-Object -First 2
