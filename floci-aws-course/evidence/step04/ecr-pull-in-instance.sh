#!/bin/bash
# Pull an image from Floci ECR inside an EC2 instance and run it on port 8080.
# Floci recognises registry traffic by its Host name (<account>.dkr.ecr.<region>.localhost), so inside
# the instance we point that name at Floci's container IP with /etc/hosts (only inside this instance).
REG=000000000000.dkr.ecr.us-east-1.localhost:4566
FLOCI_IP=$(getent hosts floci | awk '{print $1; exit}')
grep -q dkr.ecr /etc/hosts || echo "$FLOCI_IP 000000000000.dkr.ecr.us-east-1.localhost" >> /etc/hosts
echo "Floci IP: $FLOCI_IP"; grep dkr.ecr /etc/hosts
IMG=$REG/spike/nginx:1.27-alpine
# The name resolves to a non-loopback IP here, so dockerd must be told to use plain HTTP for it.
pkill dockerd; sleep 3
(nohup setsid dockerd --storage-driver=vfs --insecure-registry $REG > /var/log/dockerd-ecr.log 2>&1 &)
for i in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
echo "--- pull WITHOUT login"; docker pull -q $IMG 2>&1 | tail -1
docker rmi -f $IMG >/dev/null 2>&1
echo "--- login with a token from GetAuthorizationToken (no aws CLI in the image, so curl)"
TOKEN=$(curl -s -X POST "$AWS_ENDPOINT_URL/" -H 'Content-Type: application/x-amz-json-1.1' \
  -H 'X-Amz-Target: AmazonEC2ContainerRegistry_V20150921.GetAuthorizationToken' \
  -H 'Authorization: AWS4-HMAC-SHA256 Credential=test/20261126/us-east-1/ecr/aws4_request, SignedHeaders=host, Signature=x' \
  -d '{}' | sed -E 's/.*"authorizationToken":"([^"]+)".*/\1/' | base64 -d | cut -d: -f2)
echo "$TOKEN" | docker login -u AWS --password-stdin $REG 2>&1 | tail -1
echo "--- pull after login"; docker pull -q $IMG 2>&1 | tail -1
docker rm -f web ecr-web >/dev/null 2>&1
docker run -d --name ecr-web -p 8080:80 $IMG >/dev/null && sleep 2
docker ps --format '{{.Names}} {{.Image}} {{.Status}}'
curl -s -m 5 -o /dev/null -w "nginx from Floci ECR on :8080 http=%{http_code}\n" http://localhost:8080/
