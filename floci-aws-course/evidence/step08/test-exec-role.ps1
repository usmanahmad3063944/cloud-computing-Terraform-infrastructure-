# Step 8: what the ECS task EXECUTION role may do (ECR pull, logs, /todo/ secrets) and may not.
function Test-Call($label, [scriptblock]$cmd) {
    $o = (& $cmd 2>&1 | Out-String) -replace '\s+', ' '
    $code = if ($LASTEXITCODE -eq 0) { "ALLOWED" } elseif ($o -match 'An error occurred \((\w+)\)') { "DENIED ($($matches[1]))" } else { "FAILED exit $LASTEXITCODE" }
    "{0,-50} {1}" -f $label, $code
}
aws logs create-log-group --log-group-name /step08/test 2>$null
. .\scripts\use-role.ps1 todo-ecs-task-execution | Out-Null
"identity: " + (aws sts get-caller-identity --query Arn --output text)
Test-Call "ecr get-authorization-token (managed policy)" { aws ecr get-authorization-token }
Test-Call "logs create-log-stream (managed policy)" { aws logs create-log-stream --log-group-name /step08/test --log-stream-name s1 }
Test-Call "ssm get-parameters /todo/app/bucket (inline)" { aws ssm get-parameters --names /todo/app/bucket }
Test-Call "s3 get todo-attachments object" { aws s3api list-objects-v2 --bucket todo-attachments }
Test-Call "ecr create-repository" { aws ecr create-repository --repository-name not-allowed }
. .\scripts\use-role.ps1 -Reset | Out-Null
aws logs delete-log-group --log-group-name /step08/test
