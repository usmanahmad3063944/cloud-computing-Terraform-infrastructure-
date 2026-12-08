# Step 10: prove IMMUTABLE tags and the lifecycle rule both ways, in todo-backend.
# Builds two tiny throwaway images (lab-1, lab-2) that differ only by a label, so they have different digests.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`. Afterwards run with -Cleanup.
param([switch]$Cleanup)
$ev   = "..\..\..\evidence\step10"
$repo = (terraform output -json ecr_repository_urls | ConvertFrom-Json).'todo-backend'
function Show-Images { aws ecr describe-images --repository-name todo-backend --query "sort_by(imageDetails,&imagePushedAt)[].[join(',',imageTags),imageDigest,imagePushedAt]" --output text }

if ($Cleanup) {
    "--- cleanup: delete lab images, restore keep_images=10, re-push the stand-in if it expired"
    aws ecr batch-delete-image --repository-name todo-backend --image-ids imageTag=lab-1 imageTag=lab-2 --query "{deleted:length(imageIds),failures:failures[].failureCode}" --output json
    terraform apply -auto-approve -no-color 2>&1 | Select-String "Apply complete|Error"
    docker push -q "${repo}:0.0.0-standin" 2>&1
    Show-Images; return
}

"--- build two throwaway images"
foreach ($n in 1, 2) {
    $ctx = Join-Path $env:TEMP "step10-lab-$n"; New-Item -ItemType Directory -Force $ctx | Out-Null
    "FROM public.ecr.aws/docker/library/alpine:3.20`nLABEL course.step10.lab=`"$n`"" | Set-Content -Encoding ascii "$ctx\Dockerfile"
    docker build -q --platform linux/amd64 -t "${repo}:lab-$n" $ctx
}

"--- A1. IMMUTABLE: push a DIFFERENT image over the existing tag 0.0.0-standin (expect REJECTED)"
docker tag "${repo}:lab-1" "${repo}:0.0.0-standin-overwrite-try"
docker tag "${repo}:lab-1" "${repo}:0.0.0-standin"
docker push -q "${repo}:0.0.0-standin" 2>&1
"exit code: $LASTEXITCODE"
"--- A2. same check through the ECR API (PutImage)"
$manifest = aws ecr batch-get-image --repository-name todo-backend --image-ids imageTag=0.0.0-standin --query "images[0].imageManifest" --output text
"(tag still points at: " + (aws ecr describe-images --repository-name todo-backend --image-ids imageTag=0.0.0-standin --query "imageDetails[0].imageDigest" --output text) + ")"
"--- A3. IMMUTABLE: push lab-1 under a NEW tag (expect ALLOWED)"
docker push -q "${repo}:lab-1" 2>&1
"exit code: $LASTEXITCODE"
docker rmi "${repo}:0.0.0-standin-overwrite-try" | Out-Null
# Put the local 0.0.0-standin tag back on the real stand-in image (it was moved to lab-1 above).
docker tag public.ecr.aws/docker/library/python:3.12-alpine "${repo}:0.0.0-standin"

"--- B1. lifecycle with keep_images=10: push lab-2 -> 3 images, nothing should expire"
docker push -q "${repo}:lab-2" 2>&1
Start-Sleep 75; Show-Images
"--- B2. terraform apply -var=ecr_keep_images=2: the OLDEST image (0.0.0-standin) should expire within ~60 s"
terraform apply -auto-approve -no-color "-var=ecr_keep_images=2" 2>&1 | Select-String "will be updated|Apply complete|Error"
aws ecr get-lifecycle-policy --repository-name todo-backend --query lifecyclePolicyText --output text
for ($i = 0; $i -lt 18; $i++) {
    $imgs = Show-Images
    if (@($imgs).Count -le 2) { break }; Start-Sleep 10
}
"after $(($i) * 10) s:"; $imgs

"--- C. image scanning (stored on Floci, not performed)"
aws ecr batch-get-repository-scanning-configuration --repository-names todo-backend --query "scanningConfigurations[0].{scanOnPush:scanOnPush,frequency:scanFrequency}" --output json
aws ecr start-image-scan --repository-name todo-backend --image-id imageTag=lab-2 2>&1
