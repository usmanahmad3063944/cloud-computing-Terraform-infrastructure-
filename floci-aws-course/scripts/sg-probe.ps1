# Test one security-group rule with a real connection (chapter 23).
#
# Usage, from the repo root after `. .\floci\env.ps1`:
#   .\scripts\sg-probe.ps1 -From frontend -To backend     # should be BLOCKED
#   .\scripts\sg-probe.ps1 -From backend  -To db          # should be ALLOWED
#
# What it does (all with the AWS CLI, nothing runs inside your running containers):
#   1. Starts ONE extra, short-lived ECS task ("aws ecs run-task") from the backend's task definition.
#      The task wears the security group of the -From tier (todo-sg-frontend, ...) and sits in that
#      tier's subnet, so to the firewall it looks exactly like a task of that tier.
#   2. Instead of the API, the task runs a 4-line Python check: try to open a TCP connection to the
#      -To tier, print ALLOWED or BLOCKED, and exit.
#   3. Prints that line from CloudWatch Logs (/todo/backend). You can also find it in the Floci UI:
#      CloudWatch Logs -> /todo/backend -> the newest stream.
# It creates no AWS resources: the task stops by itself and ECS cleans it up.
param(
    [Parameter(Mandatory)][ValidateSet("frontend", "backend", "db")] [string]$From,
    [Parameter(Mandatory)][ValidateSet("frontend", "backend", "db")] [string]$To,
    [string]$Name = "todo"
)

# Where the probe task sits and which security group it wears.
$sg = aws ec2 describe-security-groups --filters "Name=group-name,Values=$Name-sg-$From" --query "SecurityGroups[0].GroupId" --output text
$subnetName = if ($From -eq "db") { "$Name-db-a" } else { "$Name-app-a" }
$subnet = aws ec2 describe-subnets --filters "Name=tag:Name,Values=$subnetName" --query "Subnets[0].SubnetId" --output text

# Where it connects to. The database has a DNS name (Cloud Map, chapter 21). The frontend and backend
# tasks are found through their load balancer target group: it lists each task's address.
switch ($To) {
    "db" { $target = "db.$Name.local"; $port = 5432 }
    default {
        $port = if ($To -eq "backend") { 8000 } else { 80 }
        $tg = aws elbv2 describe-target-groups --names "$Name-tg-$To" --query "TargetGroups[0].TargetGroupArn" --output text
        $target = aws elbv2 describe-target-health --target-group-arn $tg --query "TargetHealthDescriptions[0].Target.Id" --output text
    }
}
if (-not $sg -or $sg -eq "None" -or -not $target -or $target -eq "None") {
    Write-Host "Could not find the security group or the target. Is the app running (chapter 23)?" -ForegroundColor Red
    return
}

# The check that runs in the probe task: 3 tries, 3 seconds each.
$check = "import socket,sys`nok=False`nfor i in range(3):`n  try:`n    socket.create_connection(('$target',$port),timeout=3).close(); ok=True; break`n  except OSError: pass`nprint('PROBE todo-sg-$From -> $To ($target):$port', 'ALLOWED' if ok else 'BLOCKED', flush=True)"
$overrides = @{ containerOverrides = @(@{ name = "backend"; command = @("python", "-c", $check) }) }
$file = Join-Path $env:TEMP "sg-probe-overrides.json"
# The JSON goes through a file: Windows PowerShell 5.1 mangles quotes in command-line arguments.
[IO.File]::WriteAllText($file, ($overrides | ConvertTo-Json -Depth 5))

Write-Host "aws ecs run-task ... wearing $Name-sg-$From in $subnetName, connecting to ${target}:$port" -ForegroundColor DarkGray
$task = aws ecs run-task --cluster $Name --task-definition "$Name-backend" --launch-type FARGATE --overrides "file://$file" `
    --network-configuration "awsvpcConfiguration={subnets=[$subnet],securityGroups=[$sg]}" --query "tasks[0].taskArn" --output text
if (-not $task -or $task -eq "None") { Write-Host "run-task failed (see the error above)." -ForegroundColor Red; return }
$id = $task.Split("/")[-1]

# Wait for the task to finish, then read its one log line.
aws ecs wait tasks-stopped --cluster $Name --tasks $task
$line = $null
for ($i = 0; $i -lt 10 -and -not $line; $i++) {
    $line = aws logs get-log-events --log-group-name "/$Name/backend" --log-stream-name "backend/backend/$id" --query "events[?contains(message,'PROBE')].message | [0]" --output text 2>$null
    if (-not $line -or $line -eq "None") { $line = $null; Start-Sleep 2 }
}
if (-not $line) { Write-Host "No result in the logs yet. Look in CloudWatch Logs: /$Name/backend, stream backend/backend/$id"; return }
$color = if ($line -match "ALLOWED") { "Green" } else { "Yellow" }
Write-Host $line -ForegroundColor $color
Write-Host "(log stream: /$Name/backend -> backend/backend/$id)" -ForegroundColor DarkGray
