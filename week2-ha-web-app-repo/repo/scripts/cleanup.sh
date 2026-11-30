#!/bin/bash
# Deletes every billable resource created by deploy.sh (run from scripts/ after instructor verification).
source ./ids.env
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-ap-south-1}"
P="week2-ha"
aws elbv2 delete-load-balancer --load-balancer-arn "$ALB"
aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB"
aws elbv2 delete-target-group --target-group-arn "$TG"
aws ec2 terminate-instances --instance-ids "$I1" "$I2"
aws ec2 wait instance-terminated --instance-ids "$I1" "$I2"
aws ec2 delete-nat-gateway --nat-gateway-id "$NAT"
aws ec2 wait nat-gateway-deleted --nat-gateway-ids "$NAT"
aws ec2 release-address --allocation-id "$EIP"
aws ec2 delete-security-group --group-id "$APPSG"
aws ec2 delete-security-group --group-id "$ALBSG"
for RT in "$PUBRT" "$PRVRT"; do
  for A in $(aws ec2 describe-route-tables --route-table-ids "$RT" --query 'RouteTables[0].Associations[?Main==`false`].RouteTableAssociationId' --output text); do
    aws ec2 disassociate-route-table --association-id "$A"; done
  aws ec2 delete-route-table --route-table-id "$RT"; done
aws ec2 detach-internet-gateway --internet-gateway-id "$IGW" --vpc-id "$VPC"
aws ec2 delete-internet-gateway --internet-gateway-id "$IGW"
for S in "$PUB1" "$PUB2" "$PRV1" "$PRV2"; do aws ec2 delete-subnet --subnet-id "$S"; done
aws ec2 delete-vpc --vpc-id "$VPC"
aws iam remove-role-from-instance-profile --instance-profile-name "$P-ssm-profile" --role-name "$P-ssm-role"
aws iam delete-instance-profile --instance-profile-name "$P-ssm-profile"
aws iam detach-role-policy --role-name "$P-ssm-role" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam delete-role --role-name "$P-ssm-role"
echo "Cleanup complete. Verify in the console: no ALB, EC2, NAT gateway or Elastic IP remains."
