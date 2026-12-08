# Step 9b: run the lab exercises as a student would (terraform apply with a switch, then the check script).
$ev = "..\..\..\evidence\step09b"
function Apply-Lab([string[]]$vars, $label) {
    "================ $label"
    $args2 = @('apply', '-auto-approve', '-no-color', '-var=ec2_lab_enabled=true') + ($vars | ForEach-Object { "-var=$_" })
    & terraform @args2 2>&1 | Select-String "will be created|will be destroyed|Apply complete|Error" | ForEach-Object { "  tf: $($_.Line.Trim())" }
    Start-Sleep 4
    & ..\..\..\scripts\ec2-lab-check.ps1 2>&1 | Where-Object { $_ -notmatch '^aws ssm' } | ForEach-Object { "  $_" }
}
# Wait until user data has finished (it runs ~2 minutes after the instance starts on Floci).
for ($i = 0; $i -lt 30; $i++) {
    $out = (& ..\..\..\scripts\ec2-lab-check.ps1 2>$null) -join ' '
    if ($out -match 'User data ran at') { break }; Start-Sleep 10
}
Apply-Lab @() '0. baseline: only HTTPS out'
Apply-Lab @('ec2_lab_allow_http_out=true') '1. exercise 1: add egress HTTP 80'
Apply-Lab @('ec2_lab_allow_http_out=true', 'ec2_lab_allow_db_out=true') '2a. exercise 2: add egress 5432 to sg-db (sg-db unchanged)'
Apply-Lab @('ec2_lab_allow_http_out=true', 'ec2_lab_allow_db_out=true', 'ec2_lab_db_allows_lab=true') '2b. exercise 2: sg-db also allows 5432 from sg-lab (AWS: ALLOWED)'
Apply-Lab @('ec2_lab_db_allows_lab=true') '2c. control: sg-db allows sg-lab, but the lab egress 5432 removed again'
Apply-Lab @() '3. back to defaults'
