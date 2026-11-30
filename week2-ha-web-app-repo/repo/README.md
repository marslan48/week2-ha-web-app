# Week 2 - Highly Available Web Application on AWS

**Student:** Arslan Mustafa | **Submission date:** 1/12/2026 | **Course:** IT-SIMPLERA SOLUTIONS - Cloud Computing AWS

## Objective
Deploy a web application on two EC2 instances in two Availability Zones behind an internet-facing Application Load Balancer (ALB). Demonstrate target health checks, traffic distribution across both backends, and ALB routing only to healthy targets.

## Architecture
![Architecture](docs/architecture.png)

- VPC `10.0.0.0/16`; public subnets `10.0.1.0/24` (AZ a) and `10.0.2.0/24` (AZ b); private subnets `10.0.11.0/24` (AZ a) and `10.0.12.0/24` (AZ b)
- ALB (internet-facing) in the public subnets, HTTP:80 listener -> target group `week2-ha-tg`
- Backend-A and Backend-B: Amazon Linux 2023, Nginx, `t3.micro`, private subnets, no public IP
- `alb-sg`: TCP 80 from `0.0.0.0/0`. `app-sg`: TCP 80 **only from `alb-sg`**. No SSH rule anywhere.
- Administration through AWS Systems Manager Session Manager

## Prerequisites
- AWS account with budget/instructor approval (ALB, EC2 and NAT Gateway are billed)
- AWS CLI v2 configured (never commit keys), `bash`, `curl`

## Deployment
```bash
cd scripts
./deploy.sh            # builds network, SGs, IAM role, 2 EC2, target group, ALB (writes ids.env)
```
Console alternative: follow section 4 of the technical report. Health check: HTTP `/health`, interval 15 s, timeout 5 s, healthy 2, unhealthy 2, success code 200.

## Validation
```bash
./validate.sh <ALB_DNS_NAME>         # 20 requests - both Backend-A and Backend-B must appear
aws elbv2 describe-target-health --target-group-arn <TG_ARN>   # both targets healthy
```
Open `http://<ALB_DNS_NAME>` and refresh repeatedly to see the backend identifier change.

## Unhealthy-target test
```bash
./failover-test.sh stop              # stops Nginx on Backend-A via Session Manager
# wait ~30-45 s -> Backend-A Unhealthy; ./validate.sh shows only Backend-B
./failover-test.sh start             # restore; Backend-A returns to Healthy
```

## Cleanup (mandatory after instructor verification)
```bash
./cleanup.sh                         # ALB, target group, EC2, NAT GW, EIP, SGs, VPC, IAM role
```

## Repository layout
`app/user-data.sh` - Nginx install + backend page + /health | `scripts/` - deploy, validate, failover-test, cleanup | `docs/` - diagram and screenshots

## Security notes
No secrets in this repo (`ids.env`, `*.pem`, `*.key` are git-ignored). Screenshots must hide account IDs.
