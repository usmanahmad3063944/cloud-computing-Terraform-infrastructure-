# Step 11 spike (temporary, CLI): does Floci 2.5.0 inject ECS container `secrets` from SSM?
# The probe prints only whether the variable is set and its LENGTH, never the value.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`.
$ev   = "..\..\..\evidence\step11"
$subs = terraform output -json subnet_ids | ConvertFrom-Json
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
$exec = terraform output -raw task_execution_role_arn

"--- GetRandomPassword"
$pw = aws secretsmanager get-random-password --password-length 24 --exclude-punctuation --query RandomPassword --output text
"generated length: $($pw.Length)"
aws ssm put-parameter --name /todo/spike/secret --type SecureString --value $pw --overwrite --query Version --output text | Out-Null
$arn = aws ssm get-parameter --name /todo/spike/secret --query Parameter.ARN --output text
"parameter ARN: $arn"
"stored type: " + (aws ssm get-parameter --name /todo/spike/secret --query Parameter.Type --output text)
"read WITHOUT decryption equals plaintext? " + ((aws ssm get-parameter --name /todo/spike/secret --query Parameter.Value --output text) -eq $pw)

aws logs create-log-group --log-group-name /step11/spike
aws ecs create-cluster --cluster-name step11spike --query cluster.status --output text | Out-Null
function Register($family, $valueFrom) {
    @{ family = $family; networkMode = 'awsvpc'; requiresCompatibilities = @('FARGATE'); cpu = '256'; memory = '512'; executionRoleArn = $exec
       containerDefinitions = @(@{ name = 'probe'; image = 'public.ecr.aws/docker/library/alpine:3.20'; essential = $true
           command = @('sh', '-c', 'if [ -n "$DB_PASSWORD" ]; then echo "DB_PASSWORD is set, length ${#DB_PASSWORD}"; else echo "DB_PASSWORD is NOT set"; fi; sleep 60')
           secrets = @(@{ name = 'DB_PASSWORD'; valueFrom = $valueFrom })
           logConfiguration = @{ logDriver = 'awslogs'; options = @{ 'awslogs-group' = '/step11/spike'; 'awslogs-region' = 'us-east-1'; 'awslogs-stream-prefix' = 's' } } }) } |
        ConvertTo-Json -Depth 10 | Set-Content -Encoding ascii "$ev\spike-td-$family.json"
    aws ecs register-task-definition --cli-input-json "file://$ev\spike-td-$family.json" --query "taskDefinition.containerDefinitions[0].secrets" --output json
}
"--- task definition stores only the reference:"
Register 'step11-secret-arn' $arn
Register 'step11-secret-name' '/todo/spike/secret' | Out-Null
Register 'step11-secret-missing' ($arn -replace 'secret$', 'does-not-exist') | Out-Null

$net = "awsvpcConfiguration={subnets=[$($subs.'app-a')],securityGroups=[$($sg.backend)]}"
$tasks = [ordered]@{}
foreach ($f in 'step11-secret-arn', 'step11-secret-name', 'step11-secret-missing') {
    $tasks[$f] = aws ecs run-task --cluster step11spike --task-definition $f --launch-type FARGATE --network-configuration $net --query "tasks[0].taskArn" --output text
}
Start-Sleep 25
foreach ($f in $tasks.Keys) {
    $t = aws ecs describe-tasks --cluster step11spike --tasks $tasks[$f] --query "tasks[0].[lastStatus,stoppedReason]" --output text
    $log = aws logs get-log-events --log-group-name /step11/spike --log-stream-name "s/probe/$($tasks[$f].Split('/')[-1])" --query "events[].message" --output text 2>$null
    "{0,-24} status: {1}  log: {2}" -f $f, ($t -replace '\s+', ' '), $log
}
"--- docker inspect: is the value visible in the container config? (prints only whether found)"
$cid = docker ps -q --filter "label=com.amazonaws.ecs.task-arn=$($tasks['step11-secret-arn'])"
if (-not $cid) { $cid = (docker ps --format '{{.ID}} {{.Names}}' | Select-String 'floci-aws-ecs' | Select-Object -First 1).ToString().Split(' ')[0] }
"container env contains the plaintext: " + [bool]((docker inspect $cid --format '{{json .Config.Env}}') -match [regex]::Escape($pw))

"--- cleanup"
foreach ($t in $tasks.Values) { aws ecs stop-task --cluster step11spike --task $t --query task.lastStatus --output text | Out-Null }
for ($i = 0; $i -lt 20; $i++) { if (-not (docker ps --format '{{.Names}}' | Select-String '^floci-aws-(sg|ecs)-')) { break }; Start-Sleep 3 }
"task containers left: " + @(docker ps --format '{{.Names}}' | Select-String '^floci-aws-(sg|ecs)-').Count
foreach ($f in $tasks.Keys) { aws ecs deregister-task-definition --task-definition "${f}:1" --query taskDefinition.status --output text | Out-Null }
aws ecs delete-cluster --cluster step11spike --query cluster.status --output text
aws logs delete-log-group --log-group-name /step11/spike
aws ssm delete-parameter --name /todo/spike/secret
