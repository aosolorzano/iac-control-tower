---
inclusion: always
---

# Conventions

## Project Context

This is an AWS infrastructure automation project that deploys an AWS Organization with Control Tower following enterprise best practices. Uses Account Factory for account provisioning (accounts are enrolled automatically).

## Conventions

- Entry point: `start.sh` (menu + profile + region input). Individual scripts don't ask for these.
- Stack names: `ct-iam-roles`, `ct-ous`, `ct-accounts`, `ct-guardrails`
- Organization structure defined in: `cloudformation/2-ous.yaml` (OUs + Security accounts)
- Accounts defined in: `cloudformation/3-accounts.yaml` (via Account Factory)
- Guardrails defined in: `cloudformation/4-guardrails.yaml`
- Account email convention: `aws-{ou-abbreviation}-{purpose}@yourdomain.com`
- SSO email convention: `{account-name}@yourdomain.com` (matches the account name)
- OU abbreviations: sec (Security), infra (Infrastructure), env (Workloads), sandbox (Sandbox)
- Region is prompted at runtime and exported to all scripts
- Bash scripts use `set -e` for fail-fast behavior
- Use `aws cloudformation deploy` (idempotent) instead of `create-stack`
- Use `--no-cli-pager` for AWS commands that return JSON responses inside scripts
- Suppress detailed AWS errors with `2>/dev/null` and show generic messages instead
- Scripts live in `scripts/` directory
- Common/shared logic goes in `common/` directory
- CloudFormation templates go in `cloudformation/` directory
- Template file references from scripts use relative paths: `../cloudformation/` and `../common/`

## Bash Script Patterns

- Use `|| true` for commands that may fail non-critically
- Capture operation IDs from async AWS commands and poll for completion
- Use `--query` and `--output text` to extract values from AWS responses
- Never use `| [0]` in JMESPath queries with `--output text` (causes "None" artifacts)
- Variables from parent scripts are available in sourced scripts (no need to pass explicitly)

## CloudFormation Patterns

- Use `!GetAtt` to reference resources within the same template
- Use `!ImportValue` to reference exports from other stacks
- Use `!Ref` for parameters
- Use `!Sub` for string interpolation with variables
- Logical IDs use PascalCase (e.g., `SecurityOU`, `AuditAccount`)
- Account Factory accounts use `DependsOn` for sequential creation (one at a time)
- Guardrails use `DependsOn` to avoid Control Tower throttling

## OUs Excluded from Control Tower Enrollment

These OUs are never enrolled in Control Tower:
- Security (managed by Landing Zone directly)
- Suspended (managed outside CFN — created by scripts for closed accounts)
- Active (created by delete.sh for accounts that couldn't be closed)
