#!/bin/bash
# Usage: ./validate.sh <ALB_DNS_NAME>   - shows which backend answers each of 20 requests
for i in $(seq 1 20); do
  curl -s "http://$1/" | grep -o "Backend-[AB]" | head -1
done | sort | uniq -c
