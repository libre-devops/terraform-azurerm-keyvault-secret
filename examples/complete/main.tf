locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  kv_name  = "kv-${var.short}-${var.loc}-${terraform.workspace}-002"
}

data "azurerm_client_config" "current" {}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azurerm-keyvault-secret" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# A vault to hold the secrets. Access policies grant the caller secret access so the writes work
# immediately. purge_protection is off only so the example is disposable.
module "keyvault" {
  source  = "libre-devops/keyvault/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  key_vaults = {
    (local.kv_name) = {
      rbac_authorization_enabled = false
      purge_protection_enabled   = false

      # The keyvault module firewalls vaults by default (deny with AzureServices bypass). This
      # DISPOSABLE example vault opts out so the CI runner can reach the data plane without
      # per-run IP allow-listing. For a real, firewalled vault either keep the default and
      # allow-list your egress IP as below, or let the terraform-azure action do the dance for
      # you (add-current-ip-to-key-vault-before-tf-run + firewall-key-vault-name inputs).
      #
      # network_acls = {
      #   default_action = "Deny"
      #   bypass         = "AzureServices"
      #   ip_rules       = ["<your egress ip>/32"]
      # }
      #
      # NOTE: an explicit "network_acls = null" would NOT opt out: optional() replaces an explicit
      # null with the secure default. Allow is the expressible opt-out.
      network_acls = { default_action = "Allow" }
      access_policies = [
        {
          object_id          = data.azurerm_client_config.current.object_id
          secret_permissions = ["Get", "List", "Set", "Delete", "Recover", "Purge"]
        }
      ]
    }
  }
}

# A caller-side ephemeral value, to demonstrate supplying a secret value that never touches state. Any
# ephemeral source works here (an ephemeral variable, another ephemeral resource, and so on).
ephemeral "random_password" "supplied" {
  length  = 40
  special = true
}

# A value that is in this stack's state already: a managed random_password keeps its result in state.
# Passing it through secret_values_in_state (the provider's value) keeps it in state here too, which
# costs nothing, and Terraform then follows it: a change to the value reaches the vault with no
# version bump.
resource "random_password" "shared" {
  length  = 40
  special = true
}

# Complete call: every feature. A caller-supplied value (from the ephemeral resource above), a value
# kept in state (from the managed resource above), several generated secrets exercising the
# generation controls, a rotated secret (value_wo_version = 2), content_type, not_before / expiration
# dates, per-secret tags and timeouts. Apart from app-shared-key, which is in state on purpose, no
# secret value is stored in state or shown in the plan.
module "keyvault_secret" {
  source = "../../"

  key_vault_id = module.keyvault.ids[local.kv_name]
  tags         = module.tags.tags

  # Ephemeral, never persisted. Keyed by the same name as the secrets entry below.
  secret_values = {
    "app-connection-string" = ephemeral.random_password.supplied.result
  }

  # Kept in state (sensitive) and followed automatically, for a value that is in state already.
  secret_values_in_state = {
    "app-shared-key" = random_password.shared.result
  }

  secrets = {
    # Value supplied by the caller (from secret_values), with metadata and dates.
    "app-connection-string" = {
      content_type    = "text/plain"
      not_before_date = "2026-01-01T00:00:00Z"
      expiration_date = "2027-01-01T00:00:00Z"
      tags            = { Component = "app" }
    }

    # Value kept in state (from secret_values_in_state), with its own timeouts. It takes no
    # value_wo_version: Terraform detects a change to this value itself.
    "app-shared-key" = {
      content_type = "text/plain"
      timeouts     = { create = "15m", delete = "15m" }
    }

    # Simple generated secret.
    "generated-password" = {
      generate = true
      length   = 32
    }

    # Generated, alphanumeric only, rotated once (bump value_wo_version again to rotate further).
    "generated-api-key" = {
      generate         = true
      length           = 48
      special          = false
      value_wo_version = 2
    }

    # Generated with the full set of complexity controls and a custom special-character set.
    "complex-generated" = {
      generate         = true
      length           = 24
      min_lower        = 4
      min_upper        = 4
      min_numeric      = 4
      min_special      = 4
      override_special = "!#$%&*-_=+"
    }
  }
}
