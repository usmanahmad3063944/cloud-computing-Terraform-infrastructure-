# EC2 side lab (guide chapter 24): run checks INSIDE the lab instance with SSM Run Command and print the results.
# Usage: from the folder you run terraform in (labs\todo-app\envs\local), after `. .\floci\env.ps1` in the repo root:
#   ..\..\..\..\scripts\ec2-lab-check.ps1
# What it does (the same two AWS CLI calls you would type yourself):
#   1. aws ssm send-command --document-name AWS-RunShellScript --instance-ids <id> --parameters commands=[...]
#      -> SSM delivers a shell script to the instance's agent and returns a CommandId.
#   2. aws ssm get-command-invocation --command-id <CommandId> --instance-id <id>
#      -> status (Success/Failed) and the script's output.

$lab = terraform output -json ec2_lab | ConvertFrom-Json
if (-not $lab) { Write-Error "The EC2 lab is off. Set ec2_lab_enabled = true in terraform.tfvars and run terraform apply."; return }
$instance = $lab.instance_id

# The script that runs on the instance. Each line prints one result.
$script = @'
cat /opt/todo-lab/hello.txt 2>/dev/null || echo "user data: not finished yet (try again in a minute)"
code=$(curl -s -o /dev/null -m 6 -w "%{http_code}" https://public.ecr.aws/); if [ "$code" != "000" ]; then echo "HTTPS out (443) to the internet:   ALLOWED"; else echo "HTTPS out (443) to the internet:   BLOCKED"; fi
code=$(curl -s -o /dev/null -m 6 -w "%{http_code}" http://public.ecr.aws/);  if [ "$code" != "000" ]; then echo "HTTP  out (80)  to the internet:   ALLOWED"; else echo "HTTP  out (80)  to the internet:   BLOCKED"; fi
if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "Postgres to db.todo.local:5432:    ALLOWED"; else echo "Postgres to db.todo.local:5432:    BLOCKED"; fi
'@

$params = Join-Path $env:TEMP "ec2-lab-check.json"
@{ commands = @($script) } | ConvertTo-Json | Set-Content -Encoding ascii $params

Write-Host "aws ssm send-command --document-name AWS-RunShellScript --instance-ids $instance ..." -ForegroundColor DarkGray
$commandId = aws ssm send-command --document-name AWS-RunShellScript --instance-ids $instance `
    --parameters "file://$params" --comment "EC2 lab check" --query Command.CommandId --output text

Write-Host "aws ssm get-command-invocation --command-id $commandId --instance-id $instance" -ForegroundColor DarkGray
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep 2
    $status = aws ssm get-command-invocation --command-id $commandId --instance-id $instance --query Status --output text 2>$null
    if ($status -in 'Success', 'Failed', 'TimedOut', 'Cancelled') { break }
}
"Status: $status"
aws ssm get-command-invocation --command-id $commandId --instance-id $instance --query StandardOutputContent --output text
