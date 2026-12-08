# End-to-end test of the todo app through its public address, the way a browser uses it.
#   .\scripts\smoke-test.ps1                                   the app on Floci (load balancer, port 8080)
#   .\scripts\smoke-test.ps1 -BaseUrl http://localhost:8090    the local run (app\compose.yaml)
# It creates two throwaway users, and deletes the todos and files it made. Exit code 0 = all passed.
param([string]$BaseUrl = "http://localhost:8080")

$work = Join-Path $env:TEMP ("todo-smoke-" + [guid]::NewGuid())
New-Item -ItemType Directory $work | Out-Null
$script:failed = 0
$run = [guid]::NewGuid().ToString("N").Substring(0, 8)

# Print one result line.
function Assert-That([string]$What, [bool]$Ok, [string]$Detail = "") {
    if ($Ok) { Write-Host "  [OK]   $What" -ForegroundColor Green }
    else { Write-Host "  [FAIL] $What  $Detail" -ForegroundColor Red; $script:failed++ }
}

# Call the app as $User (each user has a cookie file, like a browser). Returns status, body and headers.
function Invoke-App([string]$User, [string]$Method, [string]$Path, $Json = $null, [string]$File = "", [string]$Type = "image/png") {
    $jar = Join-Path $work "$User.cookies"; $out = Join-Path $work "body"; $head = Join-Path $work "headers"
    $a = @("-s", "-X", $Method, "-b", $jar, "-c", $jar, "-o", $out, "-D", $head, "-w", "%{http_code}", "--max-time", "30")
    if ($null -ne $Json) {
        # The JSON goes through a file: Windows PowerShell 5.1 removes quotes from arguments.
        $in = Join-Path $work "request.json"
        [IO.File]::WriteAllText($in, ($Json | ConvertTo-Json -Compress))
        $a += @("-H", "Content-Type: application/json", "--data-binary", "@$in")
    }
    if ($File) { $a += @("-F", "file=@$File;type=$Type") }
    Remove-Item $out -ErrorAction Ignore
    $status = & curl.exe @a "$BaseUrl$Path"
    $text = ""; if (Test-Path $out) { $text = [IO.File]::ReadAllText($out) }
    $data = $null; try { $data = $text | ConvertFrom-Json } catch {}
    [pscustomobject]@{ Status = [int]$status; Text = $text; Data = $data; Headers = (Get-Content $head -Raw); BodyFile = $out }
}

Write-Host "Testing $BaseUrl"

Write-Host "Frontend"
$r = Invoke-App anon GET "/";        Assert-That "/ serves the React app" ($r.Status -eq 200 -and $r.Text -match 'id="root"') $r.Status
$r = Invoke-App anon GET "/login";   Assert-That "/login serves the app too (SPA fallback)" ($r.Status -eq 200 -and $r.Text -match 'id="root"') $r.Status
$r = Invoke-App anon GET "/healthz"; Assert-That "/healthz answers ok" ($r.Status -eq 200 -and $r.Text -match "ok") $r.Status

Write-Host "Backend and database"
$r = Invoke-App anon GET "/api/health"; Assert-That "/api/health (the API is alive)" ($r.Status -eq 200) $r.Status
$r = Invoke-App anon GET "/api/ready";  Assert-That "/api/ready (the API reaches Postgres)" ($r.Status -eq 200) $r.Status
$r = Invoke-App anon GET "/api/docs";   Assert-That "/api/docs (API documentation)" ($r.Status -eq 200) $r.Status

Write-Host "Accounts"
$r = Invoke-App anon GET "/api/todos"; Assert-That "todos without login are refused (401)" ($r.Status -eq 401) $r.Status
foreach ($u in "alice", "bob") {
    $r = Invoke-App $u POST "/api/auth/signup" @{ email = "$u-$run@example.com"; name = $u; password = "smoke-test-password" }
    Assert-That "$u signs up" ($r.Status -eq 201) "$($r.Status) $($r.Text)"
}
Assert-That "login cookies are HttpOnly and SameSite=strict" (([regex]::Matches($r.Headers, "(?i)set-cookie:.*httponly.*samesite=strict")).Count -eq 2)
$r = Invoke-App anon POST "/api/auth/login" @{ email = "alice-$run@example.com"; password = "wrong" }
Assert-That "a wrong password is refused (401)" ($r.Status -eq 401) $r.Status
$r = Invoke-App alice POST "/api/auth/refresh"; Assert-That "the session can be refreshed" ($r.Status -eq 200) $r.Status

Write-Host "Todos"
$r = Invoke-App alice POST "/api/todos" @{ title = "Smoke $run"; priority = "high"; due_date = "2030-01-02" }
Assert-That "create" ($r.Status -eq 201) "$($r.Status) $($r.Text)"
$todo = "/api/todos/$($r.Data.id)"
$r = Invoke-App alice GET "/api/todos?q=SMOKE%20$run"; Assert-That "search finds it" ($r.Data.total -eq 1) $r.Text
$r = Invoke-App alice GET "/api/todos?q=no-such-text"; Assert-That "search for other text finds nothing" ($r.Data.total -eq 0) $r.Text
$r = Invoke-App alice PATCH $todo @{ done = $true };   Assert-That "update" ($r.Data.done -eq $true) $r.Text
$r = Invoke-App bob GET $todo;    Assert-That "bob cannot read alice's todo (404)" ($r.Status -eq 404) $r.Status
$r = Invoke-App bob DELETE $todo; Assert-That "bob cannot delete alice's todo (404)" ($r.Status -eq 404) $r.Status

Write-Host "Attachments (S3)"
$png = Join-Path $work "pixel.png"
[IO.File]::WriteAllBytes($png, [Convert]::FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="))
$r = Invoke-App alice POST "$todo/attachments" $null $png
Assert-That "upload" ($r.Status -eq 201) "$($r.Status) $($r.Text)"
$file = "$todo/attachments/$($r.Data.id)"
$r = Invoke-App alice GET $file
Assert-That "download gives back the same bytes" ($r.Status -eq 200 -and (Get-FileHash $r.BodyFile).Hash -eq (Get-FileHash $png).Hash) $r.Status
$r = Invoke-App bob GET $file; Assert-That "bob cannot download alice's file (404)" ($r.Status -eq 404) $r.Status
$fake = Join-Path $work "fake.png"; Set-Content $fake "<script>alert(1)</script>"
$r = Invoke-App alice POST "$todo/attachments" $null $fake; Assert-That "a script named .png is refused (415)" ($r.Status -eq 415) $r.Status
$big = Join-Path $work "big.png"; $bytes = New-Object byte[] (5MB + 1); [IO.File]::ReadAllBytes($png).CopyTo($bytes, 0); [IO.File]::WriteAllBytes($big, $bytes)
$r = Invoke-App alice POST "$todo/attachments" $null $big; Assert-That "a file over 5 MB is refused (413)" ($r.Status -eq 413) $r.Status

Write-Host "Clean up"
$r = Invoke-App alice DELETE $todo; Assert-That "delete the todo and its file" ($r.Status -eq 204) $r.Status
$r = Invoke-App alice GET $file;    Assert-That "the file is gone (404)" ($r.Status -eq 404) $r.Status
$r = Invoke-App alice POST "/api/auth/logout"; Assert-That "log out" ($r.Status -eq 204) $r.Status
$r = Invoke-App alice GET "/api/auth/me";      Assert-That "after log out the session is over (401)" ($r.Status -eq 401) $r.Status

Remove-Item -Recurse -Force $work
if ($script:failed) { Write-Host "$($script:failed) check(s) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "All checks passed" -ForegroundColor Green
