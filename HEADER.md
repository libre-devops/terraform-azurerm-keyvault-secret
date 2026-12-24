<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Key Vault Secret

Key Vault secrets written with write-only values by default, so the plaintext never lands in Terraform
state.

[![CI](https://github.com/libre-devops/terraform-azurerm-keyvault-secret/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-keyvault-secret/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-keyvault-secret?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-keyvault-secret/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-keyvault-secret)](./LICENSE)

---

## Overview

Secrets keyed by name, written into a vault you pass by id. The point of this module is that a secret
value is **kept out of Terraform state by default**: it is written through the provider's write-only
`value_wo` argument, and it comes from an ephemeral source, so the plaintext exists only in transit
and in the vault. Keeping a value in state instead is an explicit choice per secret.

- **Three value sources, one per secret.** Set `generate = true` and the module generates the value
  with an `ephemeral "random_password"` (opened during apply, never persisted). Otherwise the value
  is read from the ephemeral `secret_values` variable, keyed by the same secret name; supply that from
  your own ephemeral variable or resource. Or, for a value you want Terraform to keep in state and
  follow, put it in the sensitive `secret_values_in_state` variable, which writes it through the
  provider's `value` argument.
- **Why keep a value in state.** A value in `secret_values_in_state` is stored in state (marked
  sensitive), so anyone who can read the state can read it. In return Terraform reads it back on every
  refresh: a change to the value, or to the secret in the vault outside Terraform, is planned and
  written as a new version with no version bump. That suits a value that is in state already, such as
  an access key or connection string taken from another resource. `secret_values` stays the default.
- **Rotation of write-only values is explicit.** A write-only value is not tracked in state, so
  Terraform cannot detect a change to it on its own. Bump a secret's `value_wo_version` to rotate it
  (for a generated secret this writes a freshly generated value). Leaving the version alone leaves the
  vault untouched. A secret kept in state takes no `value_wo_version`.
- **Checked before the provider sees it.** Each secret must have exactly one source: a name in both
  maps, a generated secret given a value, a name in `secret_values_in_state` that is not a secret, a
  `value_wo_version` on a secret kept in state, and a non-generated secret with no value all fail the
  plan with a message saying which.
- **No secret ever leaves in an output.** The module exports ids, names, versions, and metadata only,
  never a value, not even one kept in state. Outputs are not marked sensitive, because none of them
  are.
- **Generation controls and metadata.** `length`, `special`, `override_special`, and the `min_*` counts
  drive generation; `content_type`, `not_before_date`, `expiration_date`, and per-secret `tags` are
  passed through.

Every argument of `azurerm_key_vault_secret` can be set through an input: `value` through
`secret_values_in_state`, `value_wo` through `secret_values` or `generate`, and the rest through each
entry of `secrets`. Nothing is left out.

**Defaults:** `content_type` and `expiration_date` are unset unless you set them, as in the provider.
Content type is a free-text hint that Key Vault never acts on, so leaving it unset weakens nothing,
and any default would be a guess at what the value is. Key Vault treats expiry as informational (a
get still returns an expired secret), and no fixed date suits every secret, so the module does not
invent one; set `expiration_date` (RFC 3339) where you rotate on a schedule, as CIS asks for every
secret.

**Timeouts:** each entry in `secrets` takes `timeouts` (`create`, `read`, `update`, `delete`). Every
key is optional with no default, so the provider's own default applies unless you set one.

Requires Terraform >= 1.17 (write-only arguments and ephemeral values), azurerm >= 5.0, and the
random provider >= 3.7 (the ephemeral `random_password`). Pairs with the `keyvault` module, which
creates the vault and grants the writer access.

## Usage

```hcl
module "keyvault_secret" {
  source  = "libre-devops/keyvault-secret/azurerm"
  version = "~> 5.0"

  key_vault_id = module.keyvault.ids["kv-ldo-uks-prd-001"]
  tags         = module.tags.tags

  # An ephemeral value the caller supplies (never written to state).
  secret_values = {
    "db-connection-string" = ephemeral.random_password.db.result
  }

  # A value that is in state already, kept in state here too and followed automatically.
  secret_values_in_state = {
    "storage-access-key" = azurerm_storage_account.this.primary_access_key
  }

  secrets = {
    # Values supplied above.
    "db-connection-string" = { content_type = "text/plain" }
    "storage-access-key"   = { content_type = "text/plain" }

    # Value generated inside the module, never seen by Terraform state.
    "app-signing-key" = {
      generate        = true
      length          = 48
      expiration_date = "2027-12-31T00:00:00Z"
      timeouts        = { create = "10m" }
    }
  }
}
```

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`. No input is renamed or removed, so a
4.x call works unchanged: there is nothing a caller must change. azurerm 5 changed nothing on
`azurerm_key_vault_secret`.

New, all optional: `secret_values_in_state` (a value written through `value` and kept in state, as
an alternative to the write-only path), and `timeouts` on each entry of `secrets`.

The module now checks more before the provider does:

- a non-generated secret with no value in `secret_values` (or `secret_values_in_state`) fails the
  plan in the module; azurerm already rejected it, as `value` or `value_wo` is required;
- `value_wo_version` must be a whole number, as azurerm takes an integer.

No working 4.x call is affected. `value_wo_version` still resolves to 1 when unset.

azurerm 5 also registers no resource providers by default. The subscription needs
`Microsoft.KeyVault` registered; list it in the provider's `resource_providers_to_register`, as the
examples do.

## Examples

- [`examples/minimal`](./examples/minimal) - a single generated secret in a fresh vault.
- [`examples/complete`](./examples/complete) - every feature: a caller-supplied ephemeral value, a value
  kept in state, several generated secrets exercising the generation controls, a rotated secret,
  content type, not-before and expiration dates, per-secret tags, and timeouts.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `value_kept_out_of_state` | `azurerm_key_vault_secret` | Use `value_wo` and `value_wo_version` instead of value (`secret_values` or generate in the Libre DevOps module), so that the secret is not stored in Terraform state. Ignore this if the value is in state anyway, such as a key read from another resource. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror the action,
including the storage firewall dance; `just e2e` applies an example then always destroys it,
defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

| ID | Scope | Reason |
| --- | --- | --- |
| AVD-AZU-0013 (vault network ACL default action) | `examples/complete/main.tf` | The disposable example vault opts out of the keyvault module's deny-by-default firewall so the CI self-test runner can reach the data plane; real deployments keep the secure default, and the firewalled shape plus the terraform-azure action's key vault dance are documented alongside. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
