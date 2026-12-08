# Step 11 CLI checks. Never prints the password itself, only facts about it.
# Run from infra\envs\local after `. ..\..\..\floci\env.ps1`.
"--- 1. service and task"
aws ecs describe-services --cluster todo --services todo-db --query "services[0].{status:status,desired:desiredCount,running:runningCount,taskDef:taskDefinition,registry:serviceRegistries[0].registryArn,minHealthy:deploymentConfiguration.minimumHealthyPercent,maxPercent:deploymentConfiguration.maximumPercent}" --output json
$task = aws ecs list-tasks --cluster todo --service-name todo-db --query "taskArns[0]" --output text
aws ecs describe-tasks --cluster todo --tasks $task --query "tasks[0].{last:lastStatus,health:healthStatus,containerHealth:containers[0].healthStatus,image:containers[0].image,ip:attachments[0].details[?name=='privateIPv4Address']|[0].value,subnet:attachments[0].details[?name=='subnetId']|[0].value}" --output json

"--- 2. Cloud Map: instances registered for db"
$sd = aws servicediscovery list-services --query "Services[?Name=='db'].Id" --output text
aws servicediscovery list-instances --service-id $sd --query "Instances[].{id:Id,ip:Attributes.AWS_INSTANCE_IPV4,port:Attributes.AWS_INSTANCE_PORT}" --output json
aws servicediscovery discover-instances --namespace-name todo.local --service-name db --query "Instances[].{ip:Attributes.AWS_INSTANCE_IPV4,health:HealthStatus}" --output json
"Route 53 zone: " + (aws route53 list-hosted-zones --query "HostedZones[?Name=='todo.local.'].[Id,Config.PrivateZone]" --output text)

"--- 3. password parameter"
aws ssm describe-parameters --parameter-filters Key=Name,Values=/todo/db/password --query "Parameters[0].{name:Name,type:Type,keyId:KeyId,version:Version,tier:Tier}" --output json
$plain = aws ssm get-parameter --name /todo/db/password --with-decryption --query Parameter.Value --output text
"decrypted length: $($plain.Length), letters/digits only: $($plain -match '^[A-Za-z0-9]+$')"
"value WITHOUT --with-decryption is ciphertext (differs from plaintext): " + ((aws ssm get-parameter --name /todo/db/password --query Parameter.Value --output text) -ne $plain)

"--- 4. where the password is NOT"
"task definition holds only a reference:"
aws ecs describe-task-definition --task-definition todo-db --query "taskDefinition.containerDefinitions[0].secrets" --output json
"task definition JSON contains the plaintext: " + ((aws ecs describe-task-definition --task-definition todo-db --output json) -join '' -match [regex]::Escape($plain))
$state = (terraform state pull) -join "`n"
"Terraform state contains the plaintext: " + ($state -match [regex]::Escape($plain))
"state shows for value_wo: " + (([regex]::Match($state, '"value_wo":\s*[^,]+')).Value)

"--- 5. EFS"
$fs = terraform output -raw db_efs_id
aws efs describe-file-systems --file-system-id $fs --query "FileSystems[0].{id:FileSystemId,encrypted:Encrypted,state:LifeCycleState,mode:PerformanceMode,throughput:ThroughputMode}" --output json
aws efs describe-mount-targets --file-system-id $fs --query "MountTargets[].{subnet:SubnetId,az:AvailabilityZoneName,state:LifeCycleState,ip:IpAddress}" --output table
foreach ($mt in (aws efs describe-mount-targets --file-system-id $fs --query "MountTargets[].MountTargetId" --output text) -split '\s+') { "$mt SGs: " + (aws efs describe-mount-target-security-groups --mount-target-id $mt --query SecurityGroups --output text) }

"--- 6. database log"
$stream = aws logs describe-log-streams --log-group-name /todo/db --order-by LastEventTime --descending --query "logStreams[0].logStreamName" --output text
aws logs get-log-events --log-group-name /todo/db --log-stream-name $stream --query "events[].message" --output text | Select-String "ready to accept|PostgreSQL 17|initdb|database system" | Select-Object -Last 4
