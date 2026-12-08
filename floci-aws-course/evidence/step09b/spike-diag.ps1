# Step 9b spike diagnostics on the running spike instance (see spike-ids.txt).
$ev  = "..\..\..\evidence\step09b"
$ids = Get-Content "$ev\spike-ids.txt" | ConvertFrom-StringData
$inst = $ids.INSTANCE
$sg  = terraform output -json security_group_ids | ConvertFrom-Json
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
"--- tools and addresses"
Run-Remote 'echo shell=$0; command -v bash timeout curl nc python3 || true; ls -la /var/lib/user-data.sh /tmp 2>&1 | head -5; awk ''/32 host/ {print f} {f=$2}'' /proc/net/fib_trie | sort -u'
"--- container view from Docker"
$c = docker ps --format '{{.Names}}' | Select-String $inst | Select-Object -First 1
"container: $c"
if ($c) { docker inspect "$c" --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}}={{$v.IPAddress}} {{end}} netmode={{.HostConfig.NetworkMode}}' }
docker ps --format '{{.Names}}' | Select-String 'floci-aws-(ec2|sg)-'
"--- docker logs of the instance (user data)"
if ($c) { docker logs "$c" 2>&1 | Select-Object -Last 10 }
"--- E. positive control: rule 5432 from 0.0.0.0/0"
$ra = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0,Description=spike-any}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
Start-Sleep 3
Run-Remote 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "any -> ALLOWED"; else echo "any -> BLOCKED"; fi'
"--- F. rule 5432 from 172.16.0.0/12 (Docker range, as in Step 4)"
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $ra --query Return --output text | Out-Null
$rd = aws ec2 authorize-security-group-ingress --group-id $sg.db --ip-permissions "IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=172.16.0.0/12,Description=spike-docker}]" --query "SecurityGroupRules[0].SecurityGroupRuleId" --output text
Start-Sleep 3
Run-Remote 'if timeout 4 bash -c "</dev/tcp/db.todo.local/5432" 2>/dev/null; then echo "172.16/12 -> ALLOWED"; else echo "172.16/12 -> BLOCKED"; fi'
aws ec2 revoke-security-group-ingress --group-id $sg.db --security-group-rule-ids $rd --query Return --output text | Out-Null
"--- Floci log lines about this instance / nft"
docker logs floci --since 6m 2>&1 | Select-String -Pattern $inst, 'nft', 'user-data', 'UserData' | Select-Object -Last 12
