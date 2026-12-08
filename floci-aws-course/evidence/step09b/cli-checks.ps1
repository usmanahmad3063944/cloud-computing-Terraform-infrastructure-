# Step 9b CLI checks for the Terraform-built lab instance.
$lab = terraform output -json ec2_lab | ConvertFrom-Json
$i = $lab.instance_id
"--- instance"
aws ec2 describe-instances --instance-ids $i --query "Reservations[0].Instances[0].{state:State.Name,type:InstanceType,ami:ImageId,subnet:SubnetId,privateIp:PrivateIpAddress,publicIp:PublicIpAddress,profile:IamInstanceProfile.Arn,sgs:SecurityGroups[].GroupName,imdsTokens:MetadataOptions.HttpTokens}" --output json
"--- tags"
aws ec2 describe-tags --filters "Name=resource-id,Values=$i" --query "Tags[].[Key,Value]" --output text
"--- AMI behind the SSM public parameter"
aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 --query Parameter.Value --output text
aws ec2 describe-images --image-ids $lab.ami_id --query "Images[0].[Name,OwnerId,Architecture]" --output text
"--- user data stored on the instance (decoded)"
$b64 = aws ec2 describe-instance-attribute --instance-id $i --attribute userData --query UserData.Value --output text
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
"--- todo-sg-lab rules (from describe-security-groups)"
aws ec2 describe-security-groups --group-ids $lab.security_group_id --query "SecurityGroups[0].{inbound:IpPermissions,outbound:IpPermissionsEgress[].{proto:IpProtocol,from:FromPort,to:ToPort,cidr:IpRanges[0].CidrIp,sg:UserIdGroupPairs[0].GroupId}}" --output json
"--- instance profile -> role -> policy"
aws iam get-instance-profile --instance-profile-name todo-ec2-lab --query "InstanceProfile.Roles[].RoleName" --output text
aws iam list-attached-role-policies --role-name todo-ec2-lab --query "AttachedPolicies[].PolicyName" --output text
"--- SSM: is the instance a managed instance?"
aws ssm describe-instance-information --query "InstanceInformationList[?InstanceId=='$i'].{id:InstanceId,ping:PingStatus,platform:PlatformName}" --output json
