# Step 8 test: act as todo-backend-task and try allowed and forbidden calls.
# Run from the repo root after `. .\floci\env.ps1`:  .\evidence\step08\test-as-role.ps1

$f = Join-Path $env:TEMP "photo.txt"
[IO.File]::WriteAllText($f, "pretend this is a photo")

function Test-Call($label, [scriptblock]$cmd) {
    $o = (& $cmd 2>&1 | Out-String) -replace '\s+', ' '
    $code = if ($LASTEXITCODE -eq 0) { "ALLOWED" } elseif ($o -match 'An error occurred \((\w+)\)') { "DENIED ($($matches[1]))" } else { "FAILED exit $LASTEXITCODE" }
    "{0,-50} {1}" -f $label, $code
}

. .\scripts\use-role.ps1 todo-backend-task
"identity: " + (aws sts get-caller-identity --query Arn --output text)
Test-Call "s3 put  todo-attachments/u1/photo.txt" { aws s3 cp $f s3://todo-attachments/u1/photo.txt }
Test-Call "s3 get  todo-attachments/u1/photo.txt" { aws s3 cp s3://todo-attachments/u1/photo.txt - }
Test-Call "s3 list todo-attachments" { aws s3 ls s3://todo-attachments/u1/ }
Test-Call "s3 delete todo-attachments/u1/photo.txt" { aws s3api delete-object --bucket todo-attachments --key u1/photo.txt }
Test-Call "s3 get  floci-course-tfstate (Terraform state)" { aws s3 cp s3://floci-course-tfstate/envs/local/terraform.tfstate - }
Test-Call "s3 list all buckets" { aws s3 ls }
Test-Call "s3 delete-bucket todo-attachments" { aws s3api delete-bucket --bucket todo-attachments }
Test-Call "ssm get /todo/app/bucket" { aws ssm get-parameter --name /todo/app/bucket }
Test-Call "ssm get /other-team/secret" { aws ssm get-parameter --name /other-team/secret --with-decryption }
Test-Call "iam create-user hacker" { aws iam create-user --user-name hacker }
Test-Call "ec2 describe-vpcs" { aws ec2 describe-vpcs }
. .\scripts\use-role.ps1 -Reset
"identity: " + (aws sts get-caller-identity --query Arn --output text)
[IO.File]::Delete($f)
