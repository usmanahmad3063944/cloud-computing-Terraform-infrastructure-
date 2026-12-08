# Step 9: run probe tasks in parallel, each carrying one TERRAFORM security group, and print results.
# Usage (from infra\envs\local): ..\..\..\evidence\step09\run-probes.ps1 "label" @( @('backend','db.todo.local',5432,'ALLOW'), ... )
param([string]$Label, [object[]]$Cases)
$subs = terraform output -json subnet_ids | ConvertFrom-Json
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
$runs = @()
foreach ($c in $Cases) {
    $from, $hostName, $port, $expect = $c
    $ov = @{ containerOverrides = @(@{ name = 'probe'; environment = @(
                @{ name = 'TARGET_HOST'; value = $hostName }, @{ name = 'TARGET_PORT'; value = "$port" }, @{ name = 'PROBE_SG'; value = "todo-sg-$from" }) }) }
    $file = Join-Path $env:TEMP "ov-$from-$port.json"
    $ov | ConvertTo-Json -Depth 6 | Set-Content -Encoding ascii $file
    $arn = aws ecs run-task --cluster step09 --task-definition step09-probe --launch-type FARGATE --overrides "file://$file" --network-configuration "awsvpcConfiguration={subnets=[$($subs.'app-b')],securityGroups=[$($sg.$from)]}" --query "tasks[0].taskArn" --output text
    $runs += , @($arn, $expect, "todo-sg-$from -> ${hostName}:$port")
}
Start-Sleep 30
"=== $Label"
foreach ($r in $runs) {
    $arn, $expect, $what = $r
    $lines = (aws logs get-log-events --log-group-name /step09/tasks --log-stream-name "t/probe/$($arn.Split('/')[-1])" --query "events[].message" --output text) -split "`t"
    $ok = @($lines | Select-String 'ALLOWED').Count; $no = @($lines | Select-String 'BLOCKED').Count
    $got = if ($ok -gt 0 -and $no -eq 0) { 'ALLOW' } elseif ($no -gt 0 -and $ok -eq 0) { 'BLOCK' } else { "MIXED($ok/$no)" }
    $mark = if ($got -eq $expect) { 'PASS' } else { 'FAIL' }
    "{0,-48} expected {1,-5} got {2,-5} ({3} allowed / {4} blocked) {5}" -f $what, $expect, $got, $ok, $no, $mark
    aws ecs stop-task --cluster step09 --task $arn --query task.lastStatus --output text | Out-Null
}
