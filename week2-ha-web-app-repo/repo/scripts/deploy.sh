#!/bin/bash
# Week 2 - HA web app deployment (AWS CLI). Review and get cost approval before running.
# Requires: AWS CLI v2 configured (no keys stored in this repo). Region defaults to ap-south-1.
# Run from the scripts/ directory.
set -euo pipefail
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-ap-south-1}"
AZ1="${AZ1:-${AWS_DEFAULT_REGION}a}"; AZ2="${AZ2:-${AWS_DEFAULT_REGION}b}"
P="week2-ha"; STATE="ids.env"; : > "$STATE"
save(){ echo "$1=$2" >> "$STATE"; echo "$1=$2"; }
tag(){ aws ec2 create-tags --resources "$1" --tags Key=Name,Value="$P-$2" Key=Project,Value=week2-ha; }

# 1. Network
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --query Vpc.VpcId --output text); save VPC "$VPC"; tag "$VPC" vpc
aws ec2 modify-vpc-attribute --vpc-id "$VPC" --enable-dns-hostnames
mk_subnet(){ aws ec2 create-subnet --vpc-id "$VPC" --cidr-block "$1" --availability-zone "$2" --query Subnet.SubnetId --output text; }
PUB1=$(mk_subnet 10.0.1.0/24 $AZ1);  save PUB1 "$PUB1";  tag "$PUB1" public-a
PUB2=$(mk_subnet 10.0.2.0/24 $AZ2);  save PUB2 "$PUB2";  tag "$PUB2" public-b
PRV1=$(mk_subnet 10.0.11.0/24 $AZ1); save PRV1 "$PRV1"; tag "$PRV1" private-a
PRV2=$(mk_subnet 10.0.12.0/24 $AZ2); save PRV2 "$PRV2"; tag "$PRV2" private-b

IGW=$(aws ec2 create-internet-gateway --query InternetGateway.InternetGatewayId --output text); save IGW "$IGW"; tag "$IGW" igw
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
PUBRT=$(aws ec2 create-route-table --vpc-id "$VPC" --query RouteTable.RouteTableId --output text); save PUBRT "$PUBRT"; tag "$PUBRT" public-rt
aws ec2 create-route --route-table-id "$PUBRT" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW" >/dev/null
aws ec2 associate-route-table --route-table-id "$PUBRT" --subnet-id "$PUB1" >/dev/null
aws ec2 associate-route-table --route-table-id "$PUBRT" --subnet-id "$PUB2" >/dev/null

EIP=$(aws ec2 allocate-address --domain vpc --query AllocationId --output text); save EIP "$EIP"
NAT=$(aws ec2 create-nat-gateway --subnet-id "$PUB1" --allocation-id "$EIP" --query NatGateway.NatGatewayId --output text); save NAT "$NAT"
aws ec2 wait nat-gateway-available --nat-gateway-ids "$NAT"
PRVRT=$(aws ec2 create-route-table --vpc-id "$VPC" --query RouteTable.RouteTableId --output text); save PRVRT "$PRVRT"; tag "$PRVRT" private-rt
aws ec2 create-route --route-table-id "$PRVRT" --destination-cidr-block 0.0.0.0/0 --nat-gateway-id "$NAT" >/dev/null
aws ec2 associate-route-table --route-table-id "$PRVRT" --subnet-id "$PRV1" >/dev/null
aws ec2 associate-route-table --route-table-id "$PRVRT" --subnet-id "$PRV2" >/dev/null

# 2. Security groups (no SSH rule anywhere)
ALBSG=$(aws ec2 create-security-group --group-name "$P-alb-sg" --description "ALB SG" --vpc-id "$VPC" --query GroupId --output text); save ALBSG "$ALBSG"
aws ec2 authorize-security-group-ingress --group-id "$ALBSG" --protocol tcp --port 80 --cidr 0.0.0.0/0 >/dev/null
APPSG=$(aws ec2 create-security-group --group-name "$P-app-sg" --description "App SG - HTTP from ALB SG only" --vpc-id "$VPC" --query GroupId --output text); save APPSG "$APPSG"
aws ec2 authorize-security-group-ingress --group-id "$APPSG" --protocol tcp --port 80 --source-group "$ALBSG" >/dev/null

# 3. IAM role for Session Manager
aws iam create-role --role-name "$P-ssm-role" --assume-role-policy-document \
 '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
aws iam attach-role-policy --role-name "$P-ssm-role" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name "$P-ssm-profile" >/dev/null
aws iam add-role-to-instance-profile --instance-profile-name "$P-ssm-profile" --role-name "$P-ssm-role"
sleep 15

# 4. EC2 instances (one per AZ, private subnets, no public IP)
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 --query Parameter.Value --output text)
launch(){ sed "s/__BACKEND__/$2/" ../app/user-data.sh > /tmp/ud-$2.sh
  aws ec2 run-instances --image-id "$AMI" --instance-type t3.micro --subnet-id "$1" --security-group-ids "$APPSG" \
   --iam-instance-profile Name="$P-ssm-profile" --metadata-options HttpTokens=required \
   --no-associate-public-ip-address --user-data file:///tmp/ud-$2.sh \
   --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$P-$2},{Key=Project,Value=week2-ha}]" \
   --query 'Instances[0].InstanceId' --output text; }
I1=$(launch "$PRV1" Backend-A); save I1 "$I1"
I2=$(launch "$PRV2" Backend-B); save I2 "$I2"
aws ec2 wait instance-running --instance-ids "$I1" "$I2"

# 5. Target group with health check on /health
TG=$(aws elbv2 create-target-group --name "$P-tg" --protocol HTTP --port 80 --vpc-id "$VPC" --target-type instance \
 --health-check-protocol HTTP --health-check-path /health --health-check-interval-seconds 15 \
 --health-check-timeout-seconds 5 --healthy-threshold-count 2 --unhealthy-threshold-count 2 --matcher HttpCode=200 \
 --query 'TargetGroups[0].TargetGroupArn' --output text); save TG "$TG"
aws elbv2 modify-target-group-attributes --target-group-arn "$TG" --attributes Key=deregistration_delay.timeout_seconds,Value=30 >/dev/null
aws elbv2 register-targets --target-group-arn "$TG" --targets Id="$I1" Id="$I2"

# 6. Internet-facing ALB + listener
ALB=$(aws elbv2 create-load-balancer --name "$P-alb" --type application --scheme internet-facing \
 --subnets "$PUB1" "$PUB2" --security-groups "$ALBSG" --query 'LoadBalancers[0].LoadBalancerArn' --output text); save ALB "$ALB"
aws elbv2 create-listener --load-balancer-arn "$ALB" --protocol HTTP --port 80 --default-actions Type=forward,TargetGroupArn="$TG" >/dev/null
aws elbv2 wait load-balancer-available --load-balancer-arns "$ALB"
DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB" --query 'LoadBalancers[0].DNSName' --output text); save ALB_DNS "$DNS"
echo "Wait 2-3 minutes for targets to become healthy, then open: http://$DNS"
