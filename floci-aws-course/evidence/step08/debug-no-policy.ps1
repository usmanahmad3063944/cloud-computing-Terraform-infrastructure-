# Debug: with the backend role's only policy deleted, what is still allowed, and does it change over time?
$f = Join-Path $env:TEMP "photo.txt"
[IO.File]::WriteAllText($f, "x")
function Test-All($label) {
    . .\scripts\use-role.ps1 todo-backend-task | Out-Null
    $id = aws sts get-caller-identity --query Arn --output text
    $up = aws s3 cp $f s3://todo-attachments/u1/photo.txt 2>&1 | Out-String
    $ls = aws s3 ls s3://todo-attachments/ 2>&1 | Out-String
    $ssm = aws ssm get-parameter --name /todo/app/bucket 2>&1 | Out-String
    . .\scripts\use-role.ps1 -Reset | Out-Null
    $fmt = { param($o) if ($o -match 'An error occurred \((\w+)\)') { "DENIED($($matches[1]))" } else { "ALLOWED" } }
    "{0,-34} put={1} list={2} ssm={3}  ({4})" -f $label, (& $fmt $up), (& $fmt $ls), (& $fmt $ssm), $id
}
"policies on role now: " + (aws iam list-role-policies --role-name todo-backend-task --query PolicyNames --output text) + " | attached: " + (aws iam list-attached-role-policies --role-name todo-backend-task --query "AttachedPolicies[].PolicyName" --output text)
Test-All "A. policy present"
aws iam delete-role-policy --role-name todo-backend-task --policy-name backend-least-privilege
"policies on role now: '" + (aws iam list-role-policies --role-name todo-backend-task --query PolicyNames --output text) + "'"
Test-All "B. right after delete"
Start-Sleep 70
Test-All "C. 70 s after delete"
[IO.File]::Delete($f)
