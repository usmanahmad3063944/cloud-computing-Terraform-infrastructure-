# Step 11 functional tests against the Terraform-built todo-db service (db.todo.local).
# Probe tasks run psql (from the same pinned Postgres image) in a temporary cluster "step11".
# The password reaches the probe the same way it will reach the backend: ECS `secrets` from SSM.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`.
param([string]$Part = 'all')
$ev    = "..\..\..\evidence\step11"
$subs  = terraform output -json subnet_ids | ConvertFrom-Json
$sg    = terraform output -json security_group_ids | ConvertFrom-Json
$exec  = terraform output -raw task_execution_role_arn
$param = terraform output -raw db_password_parameter_arn
$image = 'public.ecr.aws/docker/library/postgres:17.12-alpine'

aws logs create-log-group --log-group-name /step11/probe 2>$null
aws ecs create-cluster --cluster-name step11 --query cluster.status --output text | Out-Null

# One probe task definition per password source. $SQL comes from a run-time override.
function Register($family, $execRole, $secrets, $envExtra) {
    $envs = @(@{ name = 'PGHOST'; value = 'db.todo.local' }, @{ name = 'PGUSER'; value = 'todo' }, @{ name = 'PGDATABASE'; value = 'todo' }, @{ name = 'PGCONNECT_TIMEOUT'; value = '5' }) + $envExtra
    $c = @{ name = 'probe'; image = $image; essential = $true; environment = $envs
            command = @('sh', '-c', 'echo "PROBE $PROBE_LABEL"; if out=$(psql -X -A -t -v ON_ERROR_STOP=1 -c "$SQL" 2>&1); then echo "RESULT OK: $out"; else echo "RESULT FAIL: $out"; fi; sleep 30')
            logConfiguration = @{ logDriver = 'awslogs'; options = @{ 'awslogs-group' = '/step11/probe'; 'awslogs-region' = 'us-east-1'; 'awslogs-stream-prefix' = 'p' } } }
    if ($secrets) { $c.secrets = $secrets }
    @{ family = $family; networkMode = 'awsvpc'; requiresCompatibilities = @('FARGATE'); cpu = '256'; memory = '512'; executionRoleArn = $execRole; containerDefinitions = @($c) } |
        ConvertTo-Json -Depth 10 | Set-Content -Encoding ascii "$ev\td-$family.json"
    aws ecs register-task-definition --cli-input-json "file://$ev\td-$family.json" --query taskDefinition.revision --output text | Out-Null
}
Register 'step11-psql-ssm'   $exec @(@{ name = 'PGPASSWORD'; valueFrom = $param }) @()
Register 'step11-psql-wrong' $exec $null @(@{ name = 'PGPASSWORD'; value = 'not-the-password' })

function Probe($label, $family, $sgName, $sql, $expect) {
    $ov = @{ containerOverrides = @(@{ name = 'probe'; environment = @(@{ name = 'SQL'; value = $sql }, @{ name = 'PROBE_LABEL'; value = $label }) }) }
    $f = Join-Path $env:TEMP "step11-ov.json"; $ov | ConvertTo-Json -Depth 6 | Set-Content -Encoding ascii $f
    $arn = aws ecs run-task --cluster step11 --task-definition $family --launch-type FARGATE --overrides "file://$f" --network-configuration "awsvpcConfiguration={subnets=[$($subs.'app-a')],securityGroups=[$($sg.$sgName)]}" --query "tasks[0].taskArn" --output text
    for ($i = 0; $i -lt 15; $i++) {
        Start-Sleep 3
        $msg = aws logs get-log-events --log-group-name /step11/probe --log-stream-name "p/probe/$($arn.Split('/')[-1])" --query "events[].message" --output text 2>$null
        if ("$msg" -match 'RESULT') { break }
        $st = aws ecs describe-tasks --cluster step11 --tasks $arn --query "tasks[0].[lastStatus,stoppedReason]" --output text
        if ("$st" -match '^STOPPED') { $msg = "TASK STOPPED: $st"; break }
    }
    $line = ("$msg" -split "`t" | Where-Object { $_ -match 'RESULT|TASK STOPPED' } | Select-Object -First 1) -replace '\s+', ' '
    $got = if ($line -match 'RESULT OK') { 'OK' } else { 'FAIL' }
    "{0,-60} expected {1,-4} got {2,-4} {3}`n    {4}" -f $label, $expect, $got, $(if ($got -eq $expect) { 'PASS' } else { '<<< MISMATCH' }), $line
    aws ecs stop-task --cluster step11 --task $arn --query task.lastStatus --output text | Out-Null
}

if ($Part -in 'all', 'access') {
    "=== A. access: password from SSM, security groups"
    Probe 'A1 sg-backend, password from SSM' 'step11-psql-ssm' 'backend' 'select version();' 'OK'
    Probe 'A2 sg-backend, WRONG password' 'step11-psql-wrong' 'backend' 'select 1;' 'FAIL'
    Probe 'A3 sg-frontend, password from SSM (SG blocks 5432)' 'step11-psql-ssm' 'frontend' 'select 1;' 'FAIL'
}
if ($Part -in 'all', 'persist') {
    "=== B. persistence on EFS"
    Probe 'B1 write a row' 'step11-psql-ssm' 'backend' "create table if not exists step11_check (id serial primary key, note text, at timestamptz default now()); insert into step11_check (note) values ('written before the task was replaced') returning id;" 'OK'
    $old = aws ecs list-tasks --cluster todo --service-name todo-db --query "taskArns[0]" --output text
    $oldIp = aws servicediscovery list-instances --service-id (aws servicediscovery list-services --query "Services[?Name=='db'].Id" --output text) --query "Instances[0].Attributes.AWS_INSTANCE_IPV4" --output text
    "    stopping db task $($old.Split('/')[-1]) (Cloud Map IP $oldIp) - the service must start a replacement"
    aws ecs stop-task --cluster todo --task $old --reason 'Step 11 persistence test' --query task.lastStatus --output text | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep 4
        $new = aws ecs list-tasks --cluster todo --service-name todo-db --desired-status RUNNING --query "taskArns[0]" --output text
        if ($new -and $new -ne 'None' -and $new -ne $old) {
            $st = aws ecs describe-tasks --cluster todo --tasks $new --query "tasks[0].lastStatus" --output text
            if ($st -eq 'RUNNING') { break }
        }
    }
    $newIp = aws servicediscovery list-instances --service-id (aws servicediscovery list-services --query "Services[?Name=='db'].Id" --output text) --query "Instances[].Attributes.AWS_INSTANCE_IPV4" --output text
    "    new db task $($new.Split('/')[-1]) RUNNING after ~$($i * 4) s; Cloud Map now: $newIp"
    Start-Sleep 10   # let Postgres finish starting on the existing data
    Probe 'B2 read the row from the NEW task' 'step11-psql-ssm' 'backend' "select id, note from step11_check;" 'OK'
}
if ($Part -in 'all', 'execrole') {
    "=== C. execution role without SSM permission"
    $trust = '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
    $trust | Set-Content -Encoding ascii "$env:TEMP\step11-trust.json"
    $noSsm = aws iam create-role --role-name step11-exec-no-ssm --assume-role-policy-document "file://$env:TEMP\step11-trust.json" --query Role.Arn --output text
    aws iam attach-role-policy --role-name step11-exec-no-ssm --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
    Register 'step11-psql-noperm' $noSsm @(@{ name = 'PGPASSWORD'; valueFrom = $param }) @()
    Probe 'C1 exec role has NO ssm:GetParameters (AWS: task fails to start)' 'step11-psql-noperm' 'backend' 'select 1;' 'FAIL'
}
if ($Part -in 'all', 'cleanup') {
    "=== cleanup (temporary probe resources only; the todo-db service stays)"
    Probe 'Z drop test table' 'step11-psql-ssm' 'backend' 'drop table if exists step11_check;' 'OK'
    for ($i = 0; $i -lt 20; $i++) { if (-not (aws ecs list-tasks --cluster step11 --query "taskArns" --output text)) { break }; Start-Sleep 3 }
    foreach ($f in 'step11-psql-ssm', 'step11-psql-wrong', 'step11-psql-noperm') {
        foreach ($r in (aws ecs list-task-definitions --family-prefix $f --query taskDefinitionArns --output text) -split '\s+' | Where-Object { $_ }) { aws ecs deregister-task-definition --task-definition $r --query taskDefinition.status --output text | Out-Null }
    }
    aws ecs delete-cluster --cluster step11 --query cluster.status --output text
    aws logs delete-log-group --log-group-name /step11/probe
    aws iam detach-role-policy --role-name step11-exec-no-ssm --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy 2>$null
    aws iam delete-role --role-name step11-exec-no-ssm 2>$null
    "left: probe task containers = " + @(docker ps --format '{{.Names}}' | Select-String 'floci-aws-ecs-.*-probe').Count
}
