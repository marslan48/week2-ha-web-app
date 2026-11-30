#!/bin/bash
# EC2 user data: installs Nginx and publishes a page showing a distinct backend ID.
# __BACKEND__ is replaced by scripts/deploy.sh (Backend-A / Backend-B).
set -euxo pipefail
dnf install -y nginx

TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)

cat > /usr/share/nginx/html/index.html <<HTML
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Week 2 - HA Web App</title></head>
<body style="font-family:Arial;text-align:center;margin-top:80px">
<h1>Highly Available Web Application</h1>
<h2>Served by: __BACKEND__</h2>
<p>Instance ID: ${IID}</p>
<p>Availability Zone: ${AZ}</p>
<p>Student: Arslan Mustafa | IT-SIMPLERA SOLUTIONS</p>
</body></html>
HTML

# Health-check endpoint: plain 200 response
echo "OK" > /usr/share/nginx/html/health

systemctl enable --now nginx
