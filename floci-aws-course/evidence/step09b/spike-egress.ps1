# Step 9b spike: are EGRESS rules on the instance's own security group enforced, and which destinations match?
# Temporarily opens sg-db 5432 to 0.0.0.0/0 so only the instance's egress decides.
$ev   = "..\..\..\evidence\step09b"
$ids  = Get-Content "$ev\spike-ids.txt" | ConvertFrom-StringData
$inst = $ids.INSTANCE; $lab = $ids.SG_LAB
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
function Run-Remote($cmd) {
    $p = Join-Path $env:TEMP "step09b-cmd.json"
    @{ commands = @($cmd) } | ConvertTo-Json | Set-Content -Encoding ascii $p
    $id = aws ssm send-command --instance-ids $inst --document-name AWS-RunShellScript --parameters "file://$p" --query Command.CommandId --output text
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep 2
        $st = aws ssm get-command-invocation --command-id $id --instance-id $inst --query "[Status,StandardOutputContent]" --output text 2>$null
        if ("$st" -match '^(Success|Failed|TimedOut|Cancelled)') { return ("$st" -replace '\s+', ' ').Trim() }
    }
    "no result: $st"
}
$probe = 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "db:5432 ALLOWED"; else echo "db:5432 BLOCKED"; fi; if timeout 4 bash -c "</dev/tcp/db.todo.local/22" 2>/dev/null; then echo "db:22 open?"; else echo "db:22 BLOCKED/closed"; fi'
"user data marker: " + (Run-Remote 'cat /tmp/user-data-ran.txt')
$open = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0,Description=spike-any}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
$default = aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$lab" --query "SecurityGroupRules[?IsEgress].SecurityGroupRuleId" --output text
"lab SG default egress rule(s): $default"
Start-Sleep 3
"--- E1. lab SG has its default all-outbound egress"; Run-Remote $probe
aws ec2 revoke-security-group-egress --group-id $lab --security-group-rule-ids ($default -split '\s+') --query Return --output text | Out-Null
Start-Sleep 3
"--- E2. lab SG has NO egress rule"; Run-Remote $probe
function Try-Egress($label, $perm) {
    $r = aws ec2 authorize-security-group-egress --group-id $lab --ip-permissions $perm --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
    Start-Sleep 3; "--- $label"; Run-Remote $probe
    aws ec2 revoke-security-group-egress --group-id $lab --security-group-rule-ids $r --query Return --output text | Out-Null
}
Try-Egress 'E3. egress tcp 5432 to the VPC CIDR 10.0.0.0/16' "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.0.0/16}]"
Try-Egress 'E4. egress tcp 5432 to the db SUBNETS 10.0.21.0/24' "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.21.0/24},{CidrIp=10.0.22.0/24}]"
Try-Egress 'E5. egress tcp 5432 to security group sg-db' "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$($sg.db)}]"
Try-Egress 'E6. egress tcp 5432 to 0.0.0.0/0' "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0}]"
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $open --query Return --output text | Out-Null
"sg-db temporary 0.0.0.0/0 rule removed"
