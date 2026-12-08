# Step 9b spike part 2: egress negatives (wrong destination, wrong port) and egress to the internet.
$ev   = "..\..\..\evidence\step09b"
$ids  = Get-Content "$ev\spike-ids.txt" | ConvertFrom-StringData
$inst = $ids.INSTANCE; $lab = $ids.SG_LAB
$sg   = terraform output -json security_group_ids | ConvertFrom-Json
function Run-Remote($cmd) {
    $p = Join-Path $env:TEMP "step09b-cmd.json"
    @{ commands = @($cmd) } | ConvertTo-Json | Set-Content -Encoding ascii $p
    $id = aws ssm send-command --instance-ids $inst --document-name AWS-RunShellScript --parameters "file://$p" --query Command.CommandId --output text
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep 2
        $st = aws ssm get-command-invocation --command-id $id --instance-id $inst --query "[Status,StandardOutputContent]" --output text 2>$null
        if ("$st" -match '^(Success|Failed|TimedOut|Cancelled)') { return ("$st" -replace '\s+', ' ').Trim() }
    }
    "no result: $st"
}
$db  = 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "db:5432 ALLOWED"; else echo "db:5432 BLOCKED"; fi'
$web = 'code=$(curl -s -o /dev/null -m 6 -w "%{http_code}" https://public.ecr.aws/ 2>/dev/null); if [ -n "$code" ] && [ "$code" != "000" ]; then echo "internet https ALLOWED ($code)"; else echo "internet https BLOCKED"; fi'
function Try-Egress($label, $perm, $probe) {
    $r = $null
    if ($perm) { $r = aws ec2 authorize-security-group-egress --group-id $lab --ip-permissions $perm --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text }
    Start-Sleep 3; "--- $label"; Run-Remote $probe
    if ($r) { aws ec2 revoke-security-group-egress --group-id $lab --security-group-rule-ids $r --query Return --output text | Out-Null }
}
"lab SG egress rules now: " + (aws ec2 describe-security-groups --group-ids $lab --query "length(SecurityGroups[0].IpPermissionsEgress)" --output text)
$open = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0,Description=spike-any}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
"=== to the database (sg-db temporarily open to 0.0.0.0/0 on 5432)"
Try-Egress 'N1. egress 5432 to the WRONG subnet 10.0.11.0/24 (app-a, where the instance is)' "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.11.0/24}]" $db
Try-Egress 'N2. egress on the WRONG port 5433 to sg-db' "IpProtocol=tcp,FromPort=5433,ToPort=5433,UserIdGroupPairs=[{GroupId=$($sg.db)}]" $db
Try-Egress 'N3. egress 5432 to the WRONG security group sg-frontend' "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$($sg.frontend)}]" $db
Try-Egress 'P1. egress 5432 to sg-db (control)' "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$($sg.db)}]" $db
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $open --query Return --output text | Out-Null
"=== to the internet (https://public.ecr.aws)"
Try-Egress 'I1. no egress rule' $null $web
Try-Egress 'I2. egress tcp 80 only' "IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0}]" $web
Try-Egress 'I3. egress tcp 443 to 0.0.0.0/0' "IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0}]" $web
"=== DNS needs no rule? (getent with no egress)"
Run-Remote 'getent hosts db.todo.local public.ecr.aws || echo "DNS failed"'
