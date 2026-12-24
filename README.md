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

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.7.0, < 4.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_key_vault_secret.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_key_vault_id"></a> [key\_vault\_id](#input\_key\_vault\_id) | The id of the Key Vault the secrets are written into. Parsed for the vault name in outputs. | `string` | n/a | yes |
| <a name="input_secret_values"></a> [secret\_values](#input\_secret\_values) | The values for non-generated secrets that stay out of state, keyed by the same secret name used in<br/>`secrets`. This is the default way to supply a value. This variable is ephemeral: its values are used<br/>only during the run, written through the provider's write-only `value_wo`, and never stored in plan or<br/>state. Supply it from an ephemeral source (an ephemeral variable or resource) so the plaintext never<br/>touches disk. A name goes in this map or in `secret_values_in_state`, not both. | `map(string)` | `{}` | no |
| <a name="input_secret_values_in_state"></a> [secret\_values\_in\_state](#input\_secret\_values\_in\_state) | Values for non-generated secrets that are written through the provider's `value` argument instead, so<br/>they are kept in Terraform state (marked sensitive), keyed by the same secret name used in `secrets`.<br/>Anyone who can read the state can read these values. In return Terraform reads the value back on<br/>every refresh, so a change here, or to the secret in the vault outside Terraform, is planned and<br/>written as a new version without a `value_wo_version` bump. Use it for a value that is in state<br/>already (for example an access key or connection string taken from another resource), where keeping<br/>it out of this state gains nothing and following it automatically matters; use `secret_values`<br/>otherwise. A name goes in this map or in `secret_values`, not both, and not for a generated secret. | `map(string)` | `{}` | no |
| <a name="input_secrets"></a> [secrets](#input\_secrets) | The secrets to write, keyed by secret name. This map holds only non-sensitive metadata: the secret<br/>value is never taken here. Each secret takes its value from exactly one source:<br/><br/>- `generate = true`: the module generates the value with an ephemeral random\_password (never stored).<br/>- otherwise, the ephemeral `secret_values` variable, keyed by the same secret name (the default:<br/>  written through the write-only `value_wo`, never stored in state),<br/>- or the sensitive `secret_values_in_state` variable, when the value should be kept in state and<br/>  followed automatically (written through `value`).<br/><br/>A write-only value is not tracked in state, so Terraform cannot detect a change to it on its own:<br/>bump `value_wo_version` to rotate the secret (for a generated secret this writes a freshly generated<br/>value). It defaults to 1 for write-only secrets and must be left unset for a secret in<br/>`secret_values_in_state`, whose changes Terraform detects itself.<br/><br/>`content_type` and `expiration_date` default to unset, as in the provider. Content type is a free-text<br/>hint Key Vault never acts on, and any default would be a guess at what the value is. Key Vault treats<br/>expiry as informational (a get still returns an expired secret), and no fixed default date suits<br/>every secret, so set `expiration_date` (RFC 3339) where you rotate on a schedule; CIS asks for one on<br/>every secret.<br/><br/>`timeouts` sets the secret's create, read, update and delete timeouts (for example "10m"). Each key<br/>left unset uses the provider's default. | <pre>map(object({<br/>    value_wo_version = optional(number)<br/>    content_type     = optional(string)<br/>    expiration_date  = optional(string)<br/>    not_before_date  = optional(string)<br/>    tags             = optional(map(string))<br/><br/>    # Generation controls (used only when generate = true).<br/>    generate         = optional(bool, false)<br/>    length           = optional(number, 32)<br/>    special          = optional(bool, true)<br/>    override_special = optional(string)<br/>    min_lower        = optional(number, 0)<br/>    min_upper        = optional(number, 0)<br/>    min_numeric      = optional(number, 0)<br/>    min_special      = optional(number, 0)<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every secret (merged with any per-secret tags). | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_key_vault_name"></a> [key\_vault\_name](#output\_key\_vault\_name) | The name of the Key Vault the secrets were written into, parsed from key\_vault\_id. |
| <a name="output_secret_ids"></a> [secret\_ids](#output\_secret\_ids) | Map of secret name to its versioned id. |
| <a name="output_secret_ids_zipmap"></a> [secret\_ids\_zipmap](#output\_secret\_ids\_zipmap) | Map of secret name to { name, id }, for easy composition with other modules. |
| <a name="output_secret_versionless_ids"></a> [secret\_versionless\_ids](#output\_secret\_versionless\_ids) | Map of secret name to its versionless id (always resolves to the latest version). |
| <a name="output_secrets"></a> [secrets](#output\_secrets) | Map of secret name to its metadata and ids (no value). value\_wo\_version is null for a secret kept in state. |
<!-- END_TF_DOCS -->
