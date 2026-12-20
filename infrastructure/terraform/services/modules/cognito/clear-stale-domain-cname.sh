#!/usr/bin/env bash
# Remove any stale Route53 CNAME for the Cognito custom domain before attaching
# the domain to a newly created user pool (CloudFront rejects CreateUserPoolDomain
# with 409 if the CNAME still points at a deleted CloudFront distribution).
set -euo pipefail

pool_id="${1:?Cognito user pool ID required}"
domain="${2:?Cognito custom domain required}"
zone_id="${3:?Route53 hosted zone ID required}"
region="${pool_id%%_*}"

existing_pool="$(aws --region "$region" cognito-idp describe-user-pool-domain \
  --domain "$domain" --query 'DomainDescription.UserPoolId' --output text 2>/dev/null || true)"
if [[ "$existing_pool" == "$pool_id" ]]; then
  echo "Domain $domain is already attached to $pool_id."
  exit 0
fi

fqdn="${domain%.}."
record="$(aws route53 list-resource-record-sets \
  --hosted-zone-id "$zone_id" \
  --start-record-name "$fqdn" \
  --start-record-type CNAME \
  --max-items 1 \
  --output json | jq -c --arg name "$fqdn" '
    .ResourceRecordSets[] | select(.Name == $name and .Type == "CNAME")
  ' || true)"

if [[ -z "$record" ]]; then
  echo "No stale CNAME for $fqdn."
  exit 0
fi

batch="$(jq -nc --argjson rec "$record" '{Changes: [{Action: "DELETE", ResourceRecordSet: $rec}]}')"
change_id="$(aws route53 change-resource-record-sets \
  --hosted-zone-id "$zone_id" \
  --change-batch "$batch" \
  --query 'ChangeInfo.Id' --output text)"
echo "Deleted stale CNAME for $fqdn ($change_id); waiting for INSYNC..."
aws route53 wait resource-record-sets-changed --id "$change_id"
sleep 15
echo "Stale CNAME cleared for $fqdn."
