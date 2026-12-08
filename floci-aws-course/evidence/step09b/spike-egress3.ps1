# Step 9b spike part 3 (clean rerun): every case starts from a lab SG with NO egress at all.
# sg-db is temporarily open to 0.0.0.0/0 on 5432 so that only the instance's egress decides.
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
        if ("$st" -match '^(Success|Failed|TimedOut|Cancelled)') { return ("$st" -replace '^Success\s+', '' -replace '\s+', ' ').Trim() }
    }
    "no result: $st"
}
function Clear-Egress {
    $perms = aws ec2 describe-security-groups --group-ids $lab --query "SecurityGroups[0].IpPermissionsEgress" --output json
    if (($perms | ConvertFrom-Json).Count -gt 0) {
        $f = Join-Path $env:TEMP "step09b-perms.json"; $perms | Set-Content -Encoding ascii $f
        aws ec2 revoke-security-group-egress --group-id $lab --ip-permissions "file://$f" --query Return --output text | Out-Null
    }
    $n = aws ec2 describe-security-groups --group-ids $lab --query "length(SecurityGroups[0].IpPermissionsEgress)" --output text
    if ($n -ne '0') { throw "egress not empty: $n" }
}
$db = 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo ALLOWED; else echo BLOCKED; fi'
$cases = @(
    @('no egress rule', $null, 'BLOCKED'),
    @('5432 to 0.0.0.0/0', 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0}]', 'ALLOWED'),
    @('5432 to VPC CIDR 10.0.0.0/16', 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.0.0/16}]', 'ALLOWED'),
    @('5432 to db subnets 10.0.21.0/24 + 10.0.22.0/24', 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.21.0/24},{CidrIp=10.0.22.0/24}]', 'ALLOWED'),
    @('5432 to security group sg-db', "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$($sg.db)}]", 'ALLOWED'),
    @('5432 to WRONG subnet 10.0.11.0/24 (app-a)', 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=10.0.11.0/24}]', 'BLOCKED'),
    @('WRONG port 5433 to sg-db', "IpProtocol=tcp,FromPort=5433,ToPort=5433,UserIdGroupPairs=[{GroupId=$($sg.db)}]", 'BLOCKED'),
    @('5432 to WRONG group sg-frontend', "IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=$($sg.frontend)}]", 'BLOCKED')
)
$open = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0,Description=spike-any}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
try {
    foreach ($c in $cases) {
        $label, $perm, $expect = $c
        Clear-Egress
        if ($perm) { aws ec2 authorize-security-group-egress --group-id $lab --ip-permissions $perm --query Return --output text | Out-Null }
        Start-Sleep 3
        $got = Run-Remote $db
        "{0,-50} expected {1,-8} got {2,-8} {3}" -f "egress: $label", $expect, $got, $(if ($got -eq $expect) { 'PASS' } else { '<<< MISMATCH' })
    }
} finally {
    Clear-Egress
    aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $open --query Return --output text | Out-Null
    "sg-db temporary rule removed; sg-db ingress now: " + (aws ec2 describe-security-groups --group-ids $sg.db --query "SecurityGroups[0].IpPermissions[].[FromPort,join(',',IpRanges[].CidrIp),join(',',UserIdGroupPairs[].GroupId)]" --output text)
}
