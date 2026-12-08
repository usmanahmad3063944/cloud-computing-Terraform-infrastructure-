# Step 10: an ECS task runs the image straight from Floci ECR (the address Terraform outputs),
# and a task asking for a tag that was never pushed fails to start. Temporary CLI resources, cleaned up at the end.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`.
$ev   = "..\..\..\evidence\step10"
$repo = (terraform output -json ecr_repository_urls | ConvertFrom-Json).'todo-frontend'
$subs = terraform output -json subnet_ids | ConvertFrom-Json
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
aws logs create-log-group --log-group-name /step10/tasks
aws ecs create-cluster --cluster-name step10 --query cluster.status --output text | Out-Null

function Register($family, $image) {
    @{ family = $family; networkMode = 'awsvpc'; requiresCompatibilities = @('FARGATE'); cpu = '256'; memory = '512'
       containerDefinitions = @(@{ name = 'web'; image = $image; essential = $true; portMappings = @(@{ containerPort = 80 })
           logConfiguration = @{ logDriver = 'awslogs'; options = @{ 'awslogs-group' = '/step10/tasks'; 'awslogs-region' = 'us-east-1'; 'awslogs-stream-prefix' = 't' } } }) } |
        ConvertTo-Json -Depth 10 | Set-Content -Encoding ascii "$ev\td-$family.json"
    aws ecs register-task-definition --cli-input-json "file://$ev\td-$family.json" --query taskDefinition.containerDefinitions[0].image --output text
}
"image (good): " + (Register 'step10-from-ecr' "${repo}:0.0.0-standin")
"image (bad):  " + (Register 'step10-missing-tag' "${repo}:9.9.9-never-pushed")

$net = "awsvpcConfiguration={subnets=[$($subs.'app-a')],securityGroups=[$($sg.frontend)]}"
$good = aws ecs run-task --cluster step10 --task-definition step10-from-ecr --launch-type FARGATE --network-configuration $net --query "tasks[0].taskArn" --output text
$bad  = aws ecs run-task --cluster step10 --task-definition step10-missing-tag --launch-type FARGATE --network-configuration $net --query "tasks[0].taskArn" --output text
Start-Sleep 25
"--- task status"
aws ecs describe-tasks --cluster step10 --tasks $good $bad --query "tasks[].{def:taskDefinitionArn,last:lastStatus,stop:stoppedReason,container:containers[0].reason,image:containers[0].image}" --output json
"--- nginx log lines from the ECR image (good task)"
aws logs get-log-events --log-group-name /step10/tasks --log-stream-name "t/web/$($good.Split('/')[-1])" --limit 5 --query "events[].message" --output text

"--- cleanup"
aws ecs stop-task --cluster step10 --task $good --query task.lastStatus --output text
for ($i = 0; $i -lt 20; $i++) { if (-not (docker ps --format '{{.Names}}' | Select-String '^floci-aws-(sg|ecs)-')) { break }; Start-Sleep 3 }
"task containers left: " + @(docker ps --format '{{.Names}}' | Select-String '^floci-aws-(sg|ecs)-').Count
foreach ($f in 'step10-from-ecr', 'step10-missing-tag') { aws ecs deregister-task-definition --task-definition "${f}:1" --query taskDefinition.status --output text | Out-Null }
aws ecs delete-cluster --cluster step10 --query cluster.status --output text
aws logs delete-log-group --log-group-name /step10/tasks
