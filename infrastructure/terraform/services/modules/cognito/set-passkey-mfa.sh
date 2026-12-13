#!/usr/bin/env bash
# Preserve the pool's MFA settings while enabling verified passkeys.
# Replaced by web_authn_configuration once the AWS provider supports the factor.
set -euo pipefail

pool_id="${1:?Cognito user pool ID required}"
relying_party_id="${2:?Cognito managed login hostname required}"
cognito=(aws --region "${pool_id%%_*}" --no-cli-pager --output json cognito-idp)

cli_model="$("${cognito[@]}" set-user-pool-mfa-config --generate-cli-skeleton input)"
if ! jq -e '.WebAuthnConfiguration | has("FactorConfiguration")' <<<"$cli_model" >/dev/null; then
  echo "AWS CLI must support SetUserPoolMfaConfig.WebAuthnConfiguration.FactorConfiguration." >&2
  exit 1
fi

current="$("${cognito[@]}" get-user-pool-mfa-config --user-pool-id "$pool_id" | jq -cS .)"
desired="$(jq -cS --arg rp "$relying_party_id" '
  .WebAuthnConfiguration += {
    RelyingPartyId: $rp,
    UserVerification: "required",
    FactorConfiguration: "MULTI_FACTOR_WITH_USER_VERIFICATION"
  }
' <<<"$current")"

if [[ "$current" == "$desired" ]]; then
  echo "Passkey MFA is already configured for $pool_id."
  exit 0
fi

payload="$(mktemp)"
trap 'rm -- "$payload"' EXIT
printf '%s\n' "$desired" >"$payload"
"${cognito[@]}" set-user-pool-mfa-config --user-pool-id "$pool_id" \
  --cli-input-json "file://$payload" >/dev/null
updated="$("${cognito[@]}" get-user-pool-mfa-config --user-pool-id "$pool_id" | jq -cS .)"
if [[ "$updated" != "$desired" ]]; then
  echo "Cognito did not return the expected MFA configuration for $pool_id." >&2
  exit 1
fi
echo "Configured passkey MFA for $pool_id."
