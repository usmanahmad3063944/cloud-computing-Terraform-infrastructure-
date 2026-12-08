# Point the AWS CLI (and Terraform/boto3) at local Floci for THIS PowerShell window only.
# Usage, from the repo root:  . .\floci\env.ps1     (the leading dot + space keeps the settings in your window)
# We do not set these permanently so that a real AWS profile is never silently redirected.

# Use the dummy "floci" profile (access key "test"), never real AWS keys.
$env:AWS_PROFILE = "floci"
# Send every AWS API call to Floci instead of *.amazonaws.com (supported by AWS CLI v2 and current SDKs).
$env:AWS_ENDPOINT_URL = "http://localhost:4566"
# Region used by Floci by default.
$env:AWS_REGION = "us-east-1"
Write-Host "AWS CLI now targets Floci at $env:AWS_ENDPOINT_URL (profile $env:AWS_PROFILE)"
