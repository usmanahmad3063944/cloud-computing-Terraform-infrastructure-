# Step 9 cleanup: remove the temporary CLI test resources WITHOUT restarting Floci
# (a restart with tasks running orphans ENIs, which then block security group deletion).
$ev = "..\..\..\evidence\step09"
$ids = Get-Content "$ev\test-ids.txt" | ConvertFrom-StringData
foreach ($s in 'db', 'backend') {
    aws ecs update-service --cluster step09 --service $s --desired-count 0 --query service.desiredCount --output text | Out-Null
}
foreach ($t in (aws ecs list-tasks --cluster step09 --query taskArns --output text) -split '\s+' | Where-Object { $_ }) {
    aws ecs stop-task --cluster step09 --task $t --query task.lastStatus --output text | Out-Null
}
foreach ($s in 'db', 'backend') { aws ecs delete-service --cluster step09 --service $s --force --query service.status --output text }
for ($i = 0; $i -lt 30; $i++) {
    $left = docker ps --format '{{.Names}}' | Select-String -Pattern '^floci-aws-(sg|ecs)-'
    if (-not $left) { break }; Start-Sleep 3
}
"task containers left: $(@($left).Count)"
aws servicediscovery delete-service --id ($ids.SD_DB -split '/')[-1]
aws servicediscovery delete-service --id ($ids.SD_BE -split '/')[-1]
aws servicediscovery delete-namespace --id $ids.NS --query OperationId --output text | Out-Null
foreach ($f in 'step09-db', 'step09-backend', 'step09-probe') {
    aws ecs deregister-task-definition --task-definition "${f}:1" --query taskDefinition.status --output text | Out-Null
}
aws ecs delete-cluster --cluster step09 --query cluster.status --output text
aws logs delete-log-group --log-group-name /step09/tasks
"--- leftovers check"
"namespaces: " + (aws servicediscovery list-namespaces --query "Namespaces[].Name" --output text)
"clusters:   " + (aws ecs list-clusters --query clusterArns --output text)
"active task defs: " + (aws ecs list-task-definitions --status ACTIVE --query taskDefinitionArns --output text)
