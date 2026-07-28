# AWS Organizations with Control Tower

For more details about this project, please visit the technical article on [Medium](https://aosolorzano.medium.com/automating-aws-control-tower-with-cloudformation-for-your-professional-projects-0d39d21bf221)

## Overview

This project automates the deployment of an AWS multi-account organization using AWS Control Tower, following enterprise best practices. It sets up a Landing Zone with organizational units (OUs), accounts (via Account Factory), guardrails, and governance baselines using a combination of Bash scripts and CloudFormation templates.

Use this as a foundation for your own AWS multi-account setup, regardless of your workload type.

## Prerequisites

- AWS CLI v2 installed and configured.
- A new AWS account to be used as the Management Account.
- Temporary root access keys for the initial bootstrap (delete after setup).
- Create an AWS Organization manually before running the scripts.
- **Mandatory**: Request a quota increase for "Maximum number of accounts in an organization" to at least 15 via AWS Console → Service Quotas → AWS Organizations. Note: this service only appears after the organization is created. New accounts have a hidden limit of 4-5 accounts even if the console shows 10. **Wait for approval before running the scripts.**

## Project Structure

```
.
├── start.sh                          # Entry point (menu + AWS profile + region input)
├── README.md                         # Documentation for users/readers
├── scripts/
│   ├── create.sh                     # Full setup: Organization + Control Tower
│   ├── update.sh                     # Add new OUs, accounts, and guardrails
│   └── delete.sh                     # Tear down all resources
├── common/
│   └── register-and-enroll.sh        # Shared logic for OU registration in Control Tower
└── cloudformation/
    ├── 1-iam-roles.yaml              # IAM roles required by Control Tower
    ├── 2-ous.yaml                    # OUs and Security accounts
    ├── 3-accounts.yaml               # Accounts via Account Factory (auto-enrolled)
    └── 4-guardrails.yaml             # Control Tower guardrails
```

## Usage

### Running the Project

```bash
./start.sh
```

This presents an interactive menu to select the operation (Create, Update, or Delete), asks for the AWS profile name, and the AWS region.

### Initial Setup

Select option `1` from the menu. This performs the following steps:
1. Validates that an AWS Organization exists.
2. Deploys IAM roles required by Control Tower.
3. Creates OUs and Security accounts (Audit + Log Archive).
4. Creates the Control Tower Landing Zone.
5. Waits for the Landing Zone to become active.
6. Grants access to the Service Catalog portfolio.
7. Registers OUs in Control Tower.
8. Creates accounts via Account Factory (auto-enrolled in Control Tower).
9. Applies guardrails (region deny, deny root access keys).

### Adding OUs or Accounts

1. Edit `cloudformation/2-ous.yaml` to add new OUs.
2. Edit `cloudformation/3-accounts.yaml` to add new accounts.
3. Edit `cloudformation/4-guardrails.yaml` to add guardrails for new OUs.
4. Select option `2` from the menu.

### Tear Down

Select option `3` from the menu.

This removes the Landing Zone, closes member accounts, cleans up Identity Center, and deletes CloudFormation stacks. Closed accounts are moved to a "Suspended" OU and remain for 90 days before permanent deletion.

## Configuration

Organization structure is defined across these files:

**`cloudformation/2-ous.yaml`** — OUs and Security accounts:
- Organizational units and their hierarchy.
- Audit and Log Archive accounts (needed before Landing Zone creation).
- Account emails as parameters at the top.

**`cloudformation/3-accounts.yaml`** — Workload accounts via Account Factory:
- All non-security accounts (Network, Dev, Test, Stage, Prod, etc.).
- Account emails and SSO user emails as parameters at the top.
- Accounts are created sequentially and auto-enrolled in Control Tower.

**`cloudformation/4-guardrails.yaml`** — Guardrails:
- Region deny: restricts operations to the configured region.
- Deny root access keys: prevents root user access key creation.
- Uses global Control Catalog ARNs (region-independent).

Other configuration:
- **Region**: Prompted at runtime via `start.sh`.
- **Landing Zone version**: `4.0` (defined in `scripts/create.sh`).
- **Baseline version**: `5.0` (defined in `common/register-and-enroll.sh`).

## Important Notes

- New AWS accounts may have a hidden account creation limit below the default quota of 10. Request a quota increase before running the scripts.
- The organization must exist before running the create script.
- Account Factory creates accounts sequentially (~5-10 min each). Total deployment may take 60+ minutes.
- SSO user emails can be reused across executions (they are recreated with Identity Center).
- Account emails cannot be reused once the account is closed (blocked for 90 days).
- The `delete.sh` script cannot fully remove the organization if closed accounts exist.
- Suspended (closed) accounts count against the Organizations quota for 90 days.
