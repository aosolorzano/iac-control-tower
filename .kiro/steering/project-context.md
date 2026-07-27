---
inclusion: always
---

# Project Context

## Vision

Automate the deployment of an AWS multi-account organization using Control Tower and Account Factory, following enterprise best practices. This project provides a reusable foundation that any team or individual can use as a starting point for their own AWS multi-account setup.

## Organization Structure

```
Root
├── Security OU (managed by Control Tower Landing Zone)
│   ├── Audit Account
│   └── Log Archive Account
├── Infrastructure OU
│   ├── Network Account
│   └── Shared Services Account
├── Workloads OU
│   ├── Dev Account
│   ├── Test Account
│   ├── Stage Account
│   └── Prod Account
├── Sandbox OU
│   └── Sandbox Account
└── Suspended OU (managed outside CFN, for closed accounts)
```

## Account Provisioning

- Security accounts (Audit, Log Archive): created with `AWS::Organizations::Account` in `2-ous.yaml` (needed before Landing Zone)
- All other accounts: created with `AWS::ServiceCatalog::CloudFormationProvisionedProduct` in `3-accounts.yaml` (Account Factory)
- Account Factory requires `ProductId` + `ProvisioningArtifactId` (obtained dynamically in scripts)
  - `ProductName` alone fails when multiple provisioning artifacts exist with the same name
  - Scripts query Service Catalog API to get the active artifact ID at runtime
- Accounts are created sequentially (DependsOn) to avoid throttling (~5-10 min each)
- Account Factory creates accounts already enrolled in Control Tower (no reset-enabled-baseline needed)

## SSO Users

Each account gets an SSO user in Identity Center. Convention: email matches the account name.

- Network → `network@yourdomain.com`
- Shared Services → `shared-services@yourdomain.com`
- Dev → `dev@yourdomain.com`
- Test → `test@yourdomain.com`
- Stage → `stage@yourdomain.com`
- Prod → `prod@yourdomain.com`
- Sandbox → `sandbox@yourdomain.com`

SSO emails are reusable across executions (recreated with Identity Center).

## Control Tower Configuration

- Landing Zone version: 4.0
- Baseline version: 5.0
- Home region: configurable (prompted at runtime, default us-east-1)
- Governed regions: single region (to minimize costs)
- Auto-enrollment: Enabled (INHERITANCE_DRIFT remediation type)
- Backup: Disabled
- Guardrails: Region deny and Deny root access keys (applied to Infrastructure, Workloads, Sandbox OUs)
- Control ARNs: Use global ARNs from Control Catalog (region-independent, same for all accounts)
  - Region deny (OU-level): `arn:aws:controlcatalog:::control/ka8e3pkqefnjsxuyc26ji580`
  - Deny root access keys: `arn:aws:controlcatalog:::control/8ui9y3oace2513xarz8aqojl7`
- Note: Legacy regional ARNs (`arn:aws:controltower:{region}::control/...`) do not work. Always use global Control Catalog ARNs.

## Architecture

- `2-ous.yaml`: defines OUs and Security accounts (created before LZ)
- `3-accounts.yaml`: defines workload accounts via Account Factory (created after OUs are registered)
- `4-guardrails.yaml`: defines Control Tower guardrails (imports OU ARNs from `2-ous.yaml`)
- `1-iam-roles.yaml`: IAM roles required by Control Tower (prerequisite)
- Bash scripts orchestrate operations that CloudFormation cannot handle (Landing Zone, enable-baseline)
- `register-and-enroll.sh` handles OU registration in Control Tower with polling for async operations
- `create.sh` does NOT need reset-enabled-baseline (Account Factory enrolls accounts automatically)
- `update.sh` does NOT need reset-enabled-baseline (Account Factory enrolls new accounts automatically)

## Key Learnings

- New AWS accounts have a hidden account creation limit (4-5) below the Service Quotas default of 10.
- The organization must exist before the scripts run (prerequisite).
- Control Tower LZ v4.0 does not define organization structure in the manifest — accounts must be in an OU under root before creating the LZ.
- `enable-baseline` is asynchronous — must poll `get-baseline-operation` for completion.
- `enable-baseline` on an OU also enrolls accounts already inside it.
- Account Factory (`AWS::ServiceCatalog::CloudFormationProvisionedProduct`) creates accounts already enrolled — no need for reset-enabled-baseline.
- Account Factory requires `ProductId` + `ProvisioningArtifactId` — using `ProductName` alone fails when multiple provisioning artifacts exist.
- Service Catalog portfolio access must be granted explicitly to the caller (even root user).
- `AWS::Organizations::Account` does not close accounts on stack deletion (implicit retain).
- Never close accounts managed by Control Tower before decommissioning the Landing Zone.
- SSO service-linked role (`AWSServiceRoleForSSO`) must be created explicitly when setting up via API.
- Identity Center is not cleaned up during LZ decommission — must be deleted separately.
- SSO user emails are reusable across executions. Account emails are blocked for 90 days after closure.
- The Service Quotas API cannot reliably query the Organizations account limit.

## Current State

- Account Factory approach (v2 of the project)
- All accounts defined in template (no commented-out accounts)
- Quota increase is a mandatory prerequisite — script will not work without it
- New AWS accounts have a hidden limit of 4-5 accounts (below the default 10 shown in console)
- Must request increase to at least 15 before running create.sh
- Suspended accounts from previous iterations count against quota for 90 days
