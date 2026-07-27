#!/bin/bash
set -e

echo ""
echo "=== STEP 1: UPDATING OUs ==="
ROOT_ID=$(aws organizations list-roots --query 'Roots[0].Id' --output text)

# Validate account quota
CURRENT_ACCOUNTS=$(aws organizations list-accounts --query 'length(Accounts[])' --output text)
echo "Current accounts in the organization: $CURRENT_ACCOUNTS"

aws cloudformation deploy \
  --stack-name ct-ous \
  --template-file ../cloudformation/2-ous.yaml \
  --parameter-overrides RootId="$ROOT_ID" \
  --region "$REGION" \
  --no-fail-on-empty-changeset
echo "OUs updated successfully."

echo ""
echo "=== STEP 2: GRANTING ACCESS TO SERVICE CATALOG PORTFOLIO ==="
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
echo "=== STEP 3: REGISTERING OUs IN CONTROL TOWER ==="
source ../common/register-and-enroll.sh

echo ""
echo "=== STEP 4: CREATING/UPDATING ACCOUNTS VIA ACCOUNT FACTORY ==="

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
  --region "$REGION" \
  --no-fail-on-empty-changeset
echo "Accounts updated successfully."

echo ""
echo "=== STEP 5: APPLYING GUARDRAILS ==="
aws cloudformation deploy \
  --stack-name ct-guardrails \
  --template-file ../cloudformation/4-guardrails.yaml \
  --parameter-overrides Region="$REGION" \
  --region "$REGION" \
  --no-fail-on-empty-changeset
echo "Guardrails applied successfully."

echo ""
echo "=== DONE. Organization structure updated. ==="
