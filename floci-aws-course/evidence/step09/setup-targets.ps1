# Step 9 test setup (temporary, CLI): two target services using the TERRAFORM security groups.
#   db.todo.local:5432       Postgres task with todo-sg-db, in db-a
#   backend.todo.local:8000  stand-in backend (python http.server) with todo-sg-backend, in app-a
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`. Writes test-ids.txt.
$ev  = "..\..\..\evidence\step09"
$vpc = terraform output -raw vpc_id
$subs = terraform output -json subnet_ids | ConvertFrom-Json
$sg  = terraform output -json security_group_ids | ConvertFrom-Json

aws servicediscovery create-private-dns-namespace --name todo.local --vpc $vpc --query OperationId --output text | Out-Null
Start-Sleep 3
$ns = aws servicediscovery list-namespaces --query "Namespaces[?Name=='todo.local'].Id" --output text
$sdDb = aws servicediscovery create-service --name db --namespace-id $ns --dns-config "NamespaceId=$ns,DnsRecords=[{Type=A,TTL=10}]" --query Service.Arn --output text
$sdBe = aws servicediscovery create-service --name backend --namespace-id $ns --dns-config "NamespaceId=$ns,DnsRecords=[{Type=A,TTL=10}]" --query Service.Arn --output text
aws ecs create-cluster --cluster-name step09 --query cluster.status --output text | Out-Null

function Register($family, $name, $image, $port, $cmd, $envs) {
    $c = @{ name = $name; image = $image; essential = $true
            logConfiguration = @{ logDriver = 'awslogs'; options = @{ 'awslogs-group' = '/step09/tasks'; 'awslogs-region' = 'us-east-1'; 'awslogs-stream-prefix' = 't' } } }
    if ($port) { $c.portMappings = @(@{ containerPort = $port; protocol = 'tcp' }) }
    if ($cmd)  { $c.command = $cmd }
    if ($envs) { $c.environment = $envs }
    @{ family = $family; networkMode = 'awsvpc'; requiresCompatibilities = @('FARGATE'); cpu = '256'; memory = '512'; containerDefinitions = @($c) } |
        ConvertTo-Json -Depth 10 | Set-Content -Encoding ascii "$ev\td-$family.json"
    aws ecs register-task-definition --cli-input-json "file://$ev\td-$family.json" --query taskDefinition.taskDefinitionArn --output text
}
Register 'step09-db' 'db' 'public.ecr.aws/docker/library/postgres:16-alpine' 5432 $null @(@{ name = 'POSTGRES_PASSWORD'; value = 'step09-only' }) | Out-Null
Register 'step09-backend' 'backend' 'public.ecr.aws/docker/library/python:3.12-alpine' 8000 @('python', '-m', 'http.server', '8000') $null | Out-Null
# Probe: tries TARGET_HOST:TARGET_PORT 4 times and prints ALLOWED / BLOCKED (set per run with overrides).
Register 'step09-probe' 'probe' 'public.ecr.aws/docker/library/alpine:3.20' $null @('sh', '-c', 'for i in 1 2 3 4; do if nc -z -w 3 $TARGET_HOST $TARGET_PORT; then echo "$PROBE_SG -> $TARGET_HOST:$TARGET_PORT ALLOWED"; else echo "$PROBE_SG -> $TARGET_HOST:$TARGET_PORT BLOCKED"; fi; sleep 2; done; sleep 120') $null | Out-Null

aws ecs create-service --cluster step09 --service-name db --task-definition step09-db --desired-count 1 --launch-type FARGATE --network-configuration "awsvpcConfiguration={subnets=[$($subs.'db-a')],securityGroups=[$($sg.db)]}" --service-registries "registryArn=$sdDb" --query service.status --output text
aws ecs create-service --cluster step09 --service-name backend --task-definition step09-backend --desired-count 1 --launch-type FARGATE --network-configuration "awsvpcConfiguration={subnets=[$($subs.'app-a')],securityGroups=[$($sg.backend)]}" --service-registries "registryArn=$sdBe" --query service.status --output text
"NS=$ns`nSD_DB=$sdDb`nSD_BE=$sdBe" | Set-Content "$ev\test-ids.txt"
for ($i = 0; $i -lt 40; $i++) {
    $r = aws ecs describe-services --cluster step09 --services db backend --query "services[].runningCount" --output text
    if ("$r" -match '^1\s+1$') { break }; Start-Sleep 4
}
"running: $r"; Start-Sleep 8
