#!/bin/bash
# Check IMDS, the Floci API and the network from inside an instance.
echo "AWS_EC2_METADATA_SERVICE_ENDPOINT=$AWS_EC2_METADATA_SERVICE_ENDPOINT"
echo "AWS_ENDPOINT_URL=$AWS_ENDPOINT_URL"
ip -4 addr show 2>/dev/null | grep inet
TOKEN=$(curl -s -m 5 -X PUT http://169.254.169.254/latest/api/token -H 'x-aws-ec2-metadata-token-ttl-seconds: 300')
echo "IMDS link-local token: ${TOKEN:-<none>}"
curl -s -m 5 -w ' [http=%{http_code}]\n' -H "x-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id
if [ -n "$AWS_EC2_METADATA_SERVICE_ENDPOINT" ]; then
  T2=$(curl -s -m 5 -X PUT "$AWS_EC2_METADATA_SERVICE_ENDPOINT/latest/api/token" -H 'x-aws-ec2-metadata-token-ttl-seconds: 300')
  curl -s -m 5 -w ' [http=%{http_code}]\n' -H "x-aws-ec2-metadata-token: $T2" "$AWS_EC2_METADATA_SERVICE_ENDPOINT/latest/meta-data/instance-id"
fi
curl -s -m 5 -o /dev/null -w "Floci API via AWS_ENDPOINT_URL: http=%{http_code}\n" "$AWS_ENDPOINT_URL/_floci/health"
curl -s -m 8 -o /dev/null -w "Internet (public.ecr.aws): http=%{http_code}\n" https://public.ecr.aws/
