#!/bin/bash
set -e

# Look at https://docs.aws.amazon.com/controltower/latest/userguide/release-notes.html
LZ_VERSION="4.0"

# PREREQUISITES:
# 1. Create an AWS Organization manually via the console or CLI.
# 2. Request a quota increase for "Maximum number of accounts in an organization"
#    to at least 15 via: AWS Console -> Service Quotas -> AWS Organizations.
#    NOTE: This service only appears after the organization is created.
#    New accounts have a hidden limit of 4-5 accounts even if the console shows 10.
# 3. Wait for the quota increase to be approved before running this script.

echo ""
echo "=== STEP 1: VALIDATING ORGANIZATION ==="
EXISTING_ORG=$(aws organizations describe-organization 2>/dev/null || true)
if [ -z "$EXISTING_ORG" ]; then
  echo "ERROR: No AWS Organization found."
  echo ""
  echo "Before running this script, you must:"
  echo "  1. Create an organization: aws organizations create-organization --feature-set ALL"
  echo "  2. Request a quota increase for 'Maximum number of accounts' to at least 15:"
  echo "     AWS Console -> Service Quotas -> AWS Organizations"
  echo "  3. Wait for the quota increase to be approved."
  exit 1
fi
echo "Organization found."

ROOT_ID=$(aws organizations list-roots --query 'Roots[0].Id' --output text)
echo "Root ID: $ROOT_ID"

# Create Suspended OU if it doesn't exist (managed outside CFN)
SUSPENDED_OU_ID=$(aws organizations list-organizational-units-for-parent \
  --parent-id "$ROOT_ID" \
  --query "OrganizationalUnits[?Name=='Suspended'].Id | [0]" --output text)
if [ -z "$SUSPENDED_OU_ID" ] || [ "$SUSPENDED_OU_ID" = "None" ]; then
  aws organizations create-organizational-unit \
    --parent-id "$ROOT_ID" \
    --name "Suspended" \
    --no-cli-pager > /dev/null 2>&1 || true
  echo "Suspended OU created."
fi

echo ""
echo "=== STEP 2: CREATING IAM ROLES ==="
aws cloudformation deploy \
  --stack-name ct-iam-roles \
  --template-file ../cloudformation/1-iam-roles.yaml \
  --capabilities CAPABILITY_NAMED_IAM \
  --region "$REGION"
echo "IAM roles created successfully."

echo ""
echo "=== STEP 3: CREATING OUs ==="
aws cloudformation deploy \
  --stack-name ct-ous \
  --template-file ../cloudformation/2-ous.yaml \
  --parameter-overrides RootId="$ROOT_ID" \
  --region "$REGION"
echo "OUs created successfully."

echo ""
echo "=== STEP 4: CREATING SECURITY ACCOUNTS ==="

AUDIT_ID=$(aws cloudformation describe-stacks \
  --stack-name ct-ous \
  --region "$REGION" \
  --query 'Stacks[0].Outputs[?OutputKey==`AuditAccountId`].OutputValue' --output text)

LOG_ARCHIVE_ID=$(aws cloudformation describe-stacks \
  --stack-name ct-ous \
  --region "$REGION" \
  --query 'Stacks[0].Outputs[?OutputKey==`LogArchiveAccountId`].OutputValue' --output text)

echo "Audit Account ID: $AUDIT_ID"
echo "Log Archive Account ID: $LOG_ARCHIVE_ID"
echo "Security accounts created successfully."

echo ""
echo "=== STEP 5: CREATING LANDING ZONE ==="
aws iam create-service-linked-role \
  --aws-service-name sso.amazonaws.com \
  > /dev/null 2>&1 || true

# Check if Landing Zone already exists
EXISTING_LZ=$(aws controltower list-landing-zones \
  --region "$REGION" \
  --query 'landingZones[0].arn' --output text 2>/dev/null || echo "")

if [ -n "$EXISTING_LZ" ] && [ "$EXISTING_LZ" != "None" ]; then
  echo "Landing Zone already exists. Skipping creation."
else

cat <<EOF >landing-zone-manifest.json
{
  "governedRegions": ["$REGION"],
  "accessManagement": {
    "enabled": true
  },
  "centralizedLogging": {
    "accountId": "$LOG_ARCHIVE_ID",
    "enabled": true,
    "configurations": {
      "loggingBucket": {
        "retentionDays": 60
      },
      "accessLoggingBucket": {
        "retentionDays": 60
      }
    }
  },
  "securityRoles": {
    "accountId": "$AUDIT_ID",
    "enabled": true
  },
  "config": {
    "accountId": "$AUDIT_ID",
    "enabled": true,
    "configurations": {
      "loggingBucket": {
        "retentionDays": 60
      },
      "accessLoggingBucket": {
        "retentionDays": 60
      }
    }
  },
  "backup": {
    "enabled": false
  }
}
EOF

OPERATION_ID=$(aws controltower create-landing-zone \
  --manifest file://landing-zone-manifest.json \
  --landing-zone-version "$LZ_VERSION" \
  --remediation-types "INHERITANCE_DRIFT" \
  --region "$REGION" \
  --query 'operationIdentifier' --output text)

echo "Landing Zone creation started (version $LZ_VERSION). Operation ID: $OPERATION_ID"

echo ""
echo "=== STEP 6: WAITING FOR LANDING ZONE ==="
echo "This may take 30-60 minutes..."

while true; do
  STATUS=$(aws controltower get-landing-zone-operation \
    --operation-identifier "$OPERATION_ID" \
    --region "$REGION" \
    --query 'operationDetails.status' --output text)
  echo "$(date '+%H:%M:%S') - Status: $STATUS"
  if [ "$STATUS" = "SUCCEEDED" ]; then
    echo "Landing Zone created successfully!"
    break
  elif [ "$STATUS" = "FAILED" ]; then
    echo "ERROR: Landing Zone creation failed."
    exit 1
  fi
  sleep 30
done

rm -f landing-zone-manifest.json
fi

echo ""
echo "=== STEP 7: GRANTING ACCESS TO SERVICE CATALOG PORTFOLIO ==="
PORTFOLIO_ID=$(aws servicecatalog list-portfolios \
  --region "$REGION" \
  --query "PortfolioDetails[?DisplayName=='AWS Control Tower Account Factory Portfolio'].Id" \
  --output text)

CALLER_ARN=$(aws sts get-caller-identity --query 'Arn' --output text)

aws servicecatalog associate-principal-with-portfolio \
  --portfolio-id "$PORTFOLIO_ID" \
  --principal-arn "$CALLER_ARN" \
  --principal-type IAM \
  --region "$REGION" 2>/dev/null || true
echo "Service Catalog portfolio access granted."

echo ""
echo "=== STEP 8: REGISTERING OUs IN CONTROL TOWER ==="
source ../common/register-and-enroll.sh

echo ""
echo "=== STEP 9: CREATING ACCOUNTS VIA ACCOUNT FACTORY ==="
echo "This may take 30-60 minutes (accounts are created sequentially)..."

PRODUCT_ID=$(aws servicecatalog search-products \
  --region "$REGION" \
  --query "ProductViewSummaries[?Name=='AWS Control Tower Account Factory'].ProductId" \
  --output text)

ARTIFACT_ID=$(aws servicecatalog list-provisioning-artifacts \
  --product-id "$PRODUCT_ID" \
  --region "$REGION" \
  --query "ProvisioningArtifactDetails[?Active==\`true\`].Id" \
  --output text)

aws cloudformation deploy \
  --stack-name ct-accounts \
  --template-file ../cloudformation/3-accounts.yaml \
  --parameter-overrides \
    AccountFactoryProductId="$PRODUCT_ID" \
    AccountFactoryArtifactId="$ARTIFACT_ID" \
  --region "$REGION"
echo "All accounts created and enrolled successfully."

echo ""
echo "=== STEP 10: APPLYING GUARDRAILS ==="
aws cloudformation deploy \
  --stack-name ct-guardrails \
  --template-file ../cloudformation/4-guardrails.yaml \
  --parameter-overrides Region="$REGION" \
  --region "$REGION"
echo "Guardrails applied successfully."

echo ""
echo "=== DONE. Organization fully deployed and governed. ==="
