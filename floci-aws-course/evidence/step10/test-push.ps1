# Step 10: log in to Floci ECR, copy two STAND-IN images into the Terraform repositories, and check them.
# Stand-ins until Phase A publishes the real app images to GHCR:
#   todo-frontend <- public.ecr.aws/nginx/nginx:1.27-alpine
#   todo-backend  <- public.ecr.aws/docker/library/python:3.12-alpine
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`.
$repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
$registry = ($repos.'todo-frontend' -split '/')[0]          # localhost:4566
$tag = '0.0.0-standin'

"--- 1. repositories (CLI)"
aws ecr describe-repositories --query "repositories[].{name:repositoryName,uri:repositoryUri,tags:imageTagMutability,scanOnPush:imageScanningConfiguration.scanOnPush}" --output table
aws ecr get-lifecycle-policy --repository-name todo-backend --query lifecyclePolicyText --output text

"--- 2. docker login"
aws ecr get-login-password | docker login --username AWS --password-stdin $registry
"--- 2b. login with a WRONG password (Floci's registry does not check credentials)"
'not-the-token' | docker login --username AWS --password-stdin $registry

"--- 3. pull, tag, push"
$copies = [ordered]@{ 'todo-frontend' = 'public.ecr.aws/nginx/nginx:1.27-alpine'; 'todo-backend' = 'public.ecr.aws/docker/library/python:3.12-alpine' }
foreach ($name in $copies.Keys) {
    $src = $copies[$name]; $dst = "$($repos.$name):$tag"
    docker pull -q $src
    docker tag $src $dst
    docker push -q $dst
    "$name local digest: " + ((docker inspect --format '{{json .RepoDigests}}' $dst | ConvertFrom-Json) | Where-Object { $_ -like "$($repos.$name)@*" })
}

"--- 4. describe-images"
foreach ($name in $copies.Keys) {
    aws ecr describe-images --repository-name $name --query "imageDetails[].{tags:join(',',imageTags),digest:imageDigest,sizeMB:to_string(imageSizeInBytes),pushed:imagePushedAt}" --output table
}
