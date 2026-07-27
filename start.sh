#!/bin/bash
set -e

SCRIPTS_DIR="$(cd "$(dirname "$0")/scripts" && pwd)"

echo ""
echo "=========================================="
echo " AWS Organizations with Control Tower"
echo "=========================================="
echo ""
echo "Operations:"
echo "  1) Create  - Full setup from scratch"
echo "  2) Update  - Add new OUs and accounts"
echo "  3) Delete  - Tear down all resources"
echo ""

read -r -p "Select an operation [1-3]: " OPERATION
read -r -p "Enter the AWS profile name: " AWS_PROFILE
export AWS_PROFILE

read -r -p "Enter the AWS region [us-east-1]: " REGION
REGION="${REGION:-us-east-1}"
export REGION

echo ""

case $OPERATION in
  1)
    cd "$SCRIPTS_DIR"
    source "$SCRIPTS_DIR/create.sh"
    ;;
  2)
    cd "$SCRIPTS_DIR"
    source "$SCRIPTS_DIR/update.sh"
    ;;
  3)
    cd "$SCRIPTS_DIR"
    source "$SCRIPTS_DIR/delete.sh"
    ;;
  *)
    echo "Invalid option. Please select 1, 2, or 3."
    exit 1
    ;;
esac
