# Step 8 / Section 6A: break the control (delete the role's policy), see the upload fail,
# then let Terraform detect the drift and put the policy back.
# Run from the repo root after `. .\floci\env.ps1`.

$f = Join-Path $env:TEMP "photo.txt"
[IO.File]::WriteAllText($f, "pretend this is a photo")
function Test-Upload($label) {
    . .\scripts\use-role.ps1 todo-backend-task | Out-Null
    $o = (aws s3api put-object --bucket todo-attachments --key u1/photo.txt --body $f 2>&1 | Out-String) -replace '\s+', ' '
    $r = if ($LASTEXITCODE -eq 0) { "ALLOWED" } elseif ($o -match 'An error occurred \((\w+)\)') { "DENIED ($($matches[1]))" } else { "FAILED (exit $LASTEXITCODE)" }
    . .\scripts\use-role.ps1 -Reset | Out-Null
    "{0,-55} upload as todo-backend-task: {1}" -f $label, $r
}

Push-Location infra\envs\local
terraform apply -auto-approve -no-color 2>&1 | Out-Null   # make sure we start from the Terraform state
Pop-Location
Test-Upload "1. policy in place"
aws iam delete-role-policy --role-name todo-backend-task --policy-name backend-least-privilege
Test-Upload "2. policy deleted by hand (simulated mistake)"
Push-Location infra\envs\local
"--- terraform plan sees the drift:"
terraform plan -no-color 2>&1 | Select-String "will be created|Plan:"
terraform apply -auto-approve -no-color 2>&1 | Select-String "Apply complete"
Pop-Location
Test-Upload "3. after terraform apply restored the policy"
aws s3api delete-object --bucket todo-attachments --key u1/photo.txt | Out-Null
[IO.File]::Delete($f)
