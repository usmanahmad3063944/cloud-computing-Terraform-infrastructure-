# Act as an IAM role in THIS PowerShell window, to test what the role may and may not do.
#
# Usage (note the dot and space at the start: it changes the current window):
#   . .\scripts\use-role.ps1 todo-backend-task     # become the role (temporary credentials)
#   aws sts get-caller-identity                     # shows ...assumed-role/todo-backend-task/...
#   aws s3 ls s3://todo-attachments                 # allowed by the role's policy
#   aws s3 ls s3://floci-course-tfstate             # AccessDenied
#   . .\scripts\use-role.ps1 -Reset                 # back to your normal floci identity
#
# How it works: `aws sts assume-role` returns a temporary access key, secret key and session token.
# The AWS CLI uses AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN environment
# variables before the keys in the "floci" profile, so every following command runs AS the role.
# The endpoint (Floci) still comes from the profile. Nothing is saved to disk.
# Works on Windows PowerShell 5.1 and PowerShell 7.

param(
    # Name of the role to assume, e.g. todo-backend-task.
    [string]$RoleName,
    # Switch back to the normal floci identity.
    [switch]$Reset
)

if ($Reset) {
    Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    Write-Host "Back to your normal identity (profile $env:AWS_PROFILE)."
    return
}

if (-not $RoleName) {
    Write-Host "Usage: . .\scripts\use-role.ps1 <role-name>    or    . .\scripts\use-role.ps1 -Reset"
    return
}

# Always assume the role from the normal identity, not from a role we already switched to.
Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue

$roleArn = "arn:aws:iam::000000000000:role/$RoleName"
# Ask STS for temporary credentials. --output json + ConvertFrom-Json gives us an object.
$json = aws sts assume-role --role-arn $roleArn --role-session-name "student-test" --query Credentials --output json
if ($LASTEXITCODE -ne 0) {
    Write-Host "Could not assume $roleArn (see the error above). Does the role exist, and does its trust policy allow you?"
    return
}
$creds = $json | ConvertFrom-Json

$env:AWS_ACCESS_KEY_ID     = $creds.AccessKeyId
$env:AWS_SECRET_ACCESS_KEY = $creds.SecretAccessKey
$env:AWS_SESSION_TOKEN     = $creds.SessionToken
Write-Host "You are now acting as role $RoleName until $($creds.Expiration). Undo with: . .\scripts\use-role.ps1 -Reset"
