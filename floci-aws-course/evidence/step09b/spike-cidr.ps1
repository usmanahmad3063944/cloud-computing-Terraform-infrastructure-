# Step 9b spike (temporary, CLI): in the CUSTOM VPC (10.0.0.0/16), which db security-group rule lets an
# EC2 instance in app-a reach db.todo.local:5432? Probes run through SSM Run Command.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`. Use -Cleanup to remove everything.
param([switch]$Cleanup)
$ev   = "..\..\..\evidence\step09b"
$vpc  = terraform output -raw vpc_id
$subs = terraform output -json subnet_ids | ConvertFrom-Json
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
$idsFile = "$ev\spike-ids.txt"

if ($Cleanup) {
    $ids = Get-Content $idsFile | ConvertFrom-StringData
    foreach ($r in 'RULE_SUBNET', 'RULE_HOST', 'RULE_DOCKER') { if ($ids[$r]) { aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $ids[$r] --query Return --output text 2>$null } }
    aws ec2 terminate-instances --instance-ids $ids.INSTANCE --query "TerminatingInstances[0].CurrentState.Name" --output text
    for ($i = 0; $i -lt 30; $i++) { if ((aws ec2 describe-instances --instance-ids $ids.INSTANCE --query "Reservations[0].Instances[0].State.Name" --output text) -eq 'terminated') { break }; Start-Sleep 3 }
    Start-Sleep 5
    aws ec2 delete-security-group --group-id $ids.SG_LAB
    "spike cleaned up"; return
}

$lab = aws ec2 create-security-group --group-name step09b-spike --description "Step 9b spike" --vpc-id $vpc --query GroupId --output text
$ud = Join-Path $env:TEMP "step09b-ud.sh"
"#!/bin/bash`necho 'user data ran at' `$(date) > /tmp/user-data-ran.txt" | Set-Content -Encoding ascii -NoNewline $ud
$inst = aws ec2 run-instances --image-id ami-amazonlinux2023 --instance-type t3.micro --subnet-id $subs.'app-a' --security-group-ids $lab --user-data "file://$ud" --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=step09b-spike}]" --query "Instances[0].InstanceId" --output text
"INSTANCE=$inst`nSG_LAB=$lab" | Set-Content $idsFile
for ($i = 0; $i -lt 40; $i++) { if ((aws ec2 describe-instances --instance-ids $inst --query "Reservations[0].Instances[0].State.Name" --output text) -eq 'running') { break }; Start-Sleep 3 }
$ip = aws ec2 describe-instances --instance-ids $inst --query "Reservations[0].Instances[0].PrivateIpAddress" --output text
"instance $inst running, reported private IP $ip"
Start-Sleep 15

function Run-Remote($cmd) {
    $p = Join-Path $env:TEMP "step09b-cmd.json"
    @{ commands = @($cmd) } | ConvertTo-Json | Set-Content -Encoding ascii $p
    $id = aws ssm send-command --instance-ids $inst --document-name AWS-RunShellScript --parameters "file://$p" --query Command.CommandId --output text
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep 2
        $st = aws ssm get-command-invocation --command-id $id --instance-id $inst --query "[Status,StandardOutputContent,StandardErrorContent]" --output text 2>$null
        if ("$st" -match '^(Success|Failed|TimedOut|Cancelled)') { return ("$st" -replace '\s+', ' ').Trim() }
    }
    "no result: $st"
}
"--- inside the instance"
Run-Remote 'cat /tmp/user-data-ran.txt; hostname -I; getent hosts db.todo.local || echo "db.todo.local does not resolve"'
$probe = 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "EC2 -> db.todo.local:5432 ALLOWED"; else echo "EC2 -> db.todo.local:5432 BLOCKED"; fi'

"--- A. no rule for the instance"
Run-Remote $probe
"--- B. rule: 5432 from the app-a subnet CIDR 10.0.11.0/24"
$rs = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.11.0/24,Description=spike-subnet}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
Add-Content $idsFile "RULE_SUBNET=$rs"; Start-Sleep 3
Run-Remote $probe
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $rs --query Return --output text | Out-Null
"--- C. rule: 5432 from the instance's own IP $ip/32"
$rh = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=$ip/32,Description=spike-host}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
Add-Content $idsFile "RULE_HOST=$rh"; Start-Sleep 3
Run-Remote $probe
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $rh --query Return --output text | Out-Null
"--- D. after revoking again (expect BLOCKED)"
Start-Sleep 3
Run-Remote $probe
