# Walks through every command in chapter 08 against lab 08. Output -> 08-commands-tour.log
$ErrorActionPreference = 'Continue'
$root = Resolve-Path "$PSScriptRoot\..\.."
. "$root\floci\env.ps1" | Out-Null
Set-Location "$root\labs\terraform-basics\08-commands"
function Step($t) { "`n########## $t" }
function Tf { terraform @args -no-color 2>&1 | ForEach-Object { "$_" }; "(exit $LASTEXITCODE)" }

Step 'fmt: badly formatted file'
Set-Content scratch.tf "resource `"aws_sqs_queue`" `"tmp`" {`nname=`"x`"`n    tags = {A=`"1`"}`n}"
Tf fmt -check -diff
Tf fmt
Get-Content scratch.tf

Step 'validate: deliberate typo'
Set-Content scratch.tf "resource `"aws_sqs_queue`" `"tmp`" {`n  name    = `"x`"`n  colour  = `"red`"`n}"
Tf validate
Remove-Item scratch.tf
Tf validate

Step 'init'
terraform init -no-color "-plugin-dir=$env:TEMP\floci-tf-plugins" 2>&1 | Select-Object -Last 2

Step 'plan -out, show, apply saved plan'
Tf plan "-out=lab.tfplan" | Select-String 'will be created|Plan:'
Tf show lab.tfplan | Select-Object -First 6
Tf apply lab.tfplan | Select-Object -Last 8

Step 'state list / state show / output / console'
Tf state list
Tf state show aws_ssm_parameter.greeting | Select-String 'name|value|version'
Tf output
Tf output -raw topic_arn; ''
'aws_sqs_queue.inbox.arn', 'upper(var.greeting)', 'length(aws_sqs_queue.inbox.name)' | terraform console -no-color

Step 'change a variable: in-place update (~)'
Tf plan -var greeting=hi | Select-String '~|->|Plan:'

Step 'drift: change the parameter and tag the queue OUTSIDE Terraform'
aws ssm put-parameter --name /tf-lab08/greeting --value "edited in the console" --overwrite --query Version
aws sqs tag-queue --queue-url http://localhost:4566/000000000000/tf-lab08-inbox --tags Owner=someone
Tf plan | Select-String 'changed outside|~ |->|\+ |- |Plan:' | Select-Object -First 15

Step 'plan -refresh-only (accept drift into state, change nothing in AWS)'
Tf plan -refresh-only | Select-String 'changed outside|->|Would|No changes' | Select-Object -First 8

Step 'apply: put things back the way the code says'
Tf apply -auto-approve | Select-Object -Last 3
aws ssm get-parameter --name /tf-lab08/greeting --query Parameter.Value
aws sqs list-queue-tags --queue-url http://localhost:4566/000000000000/tf-lab08-inbox --query Tags

Step '-replace: force a new object'
Tf plan -replace=aws_sns_topic.alerts | Select-String 'replaced|must be replaced|Plan:'

Step 'plan -destroy (preview only)'
Tf plan -destroy | Select-String 'destroyed|Plan:'
