#!/bin/bash
# Controlled failure: stop Nginx on Backend-A through Session Manager (no SSH), then restore.
# Usage: ./failover-test.sh stop|start   (reads ids.env created by deploy.sh)
source ./ids.env
case "$1" in
 stop)  CMD="systemctl stop nginx"  ;;
 start) CMD="systemctl start nginx" ;;
 *) echo "usage: $0 stop|start"; exit 1 ;;
esac
aws ssm send-command --instance-ids "$I1" --document-name AWS-RunShellScript --parameters commands="$CMD"
echo "Watch: aws elbv2 describe-target-health --target-group-arn $TG"
