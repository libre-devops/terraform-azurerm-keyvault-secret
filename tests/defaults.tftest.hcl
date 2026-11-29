# Tests for the module. azurerm is mocked (no credentials, no cloud); the random provider runs for real
# to open the ephemeral generator. command = apply is used so the ephemeral resource and the write-only
# value_wo path actually execute:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.KeyVault/vaults/kv-ldo-uks-tst-001"
}

# A supplied secret (value from the ephemeral secret_values) and a generated secret in one call.
run "supplied_and_generated" {
  command = apply

  variables {
    tags = { Environment = "tst" }
    secrets = {
      supplied = { content_type = "text/plain" }
      generated = {
        generate = true
        length   = 24
      }
    }
    secret_values = {
      supplied = "s3cr3t-value"
    }
  }

  assert {
    condition     = length(azurerm_key_vault_secret.this) == 2
    error_message = "Both the supplied and the generated secret should be created."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["supplied"].name == "supplied"
    error_message = "The secret name should be the map key."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["supplied"].content_type == "text/plain"
    error_message = "content_type should pass through."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["generated"].value_wo_version == 1
    error_message = "value_wo_version should default to 1."
  }
}

# Per-secret tags are merged over the module-level tags.
run "tags_are_merged" {
  command = apply

  variables {
    tags = { Environment = "tst", Owner = "platform" }
    secrets = {
      db = { tags = { Component = "database" } }
    }
    secret_values = { db = "connstring" }
  }

  assert {
    condition     = azurerm_key_vault_secret.this["db"].tags["Environment"] == "tst" && azurerm_key_vault_secret.this["db"].tags["Component"] == "database"
    error_message = "Module tags and per-secret tags should be merged."
  }
}

# A custom value_wo_version passes through (the caller bumps this to rotate).
run "version_passthrough" {
  command = apply

  variables {
    secrets = {
      rotated = { generate = true, value_wo_version = 3 }
    }
    secret_values = {}
  }

  assert {
    condition     = azurerm_key_vault_secret.this["rotated"].value_wo_version == 3
    error_message = "A custom value_wo_version should pass through."
  }
}

# Both dates set: exercises the date-ordering check (a good date pair should apply cleanly).
run "dated_secret" {
  command = apply

  variables {
    secrets = {
      dated = {
        generate        = true
        not_before_date = "2026-01-01T00:00:00Z"
        expiration_date = "2027-01-01T00:00:00Z"
      }
    }
    secret_values = {}
  }

  assert {
    condition     = azurerm_key_vault_secret.this["dated"].not_before_date == "2026-01-01T00:00:00Z"
    error_message = "not_before_date should pass through."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["dated"].expiration_date == "2027-01-01T00:00:00Z"
    error_message = "expiration_date should pass through."
  }
}

# An invalid secret name is rejected by variable validation.
run "rejects_invalid_secret_name" {
  command = plan

  variables {
    secrets = {
      "not a valid name!" = { generate = true }
    }
  }

  expect_failures = [var.secrets]
}

# A secret named in secret_values_in_state is written through value (kept in state) with no
# value_wo_version, while the others keep the write-only path and its default version.
run "value_in_state_alongside_write_only" {
  command = plan

  variables {
    secrets = {
      stored    = { content_type = "text/plain" }
      supplied  = {}
      generated = { generate = true }
    }
    secret_values          = { supplied = "write-only-value" }
    secret_values_in_state = { stored = "kept-in-state" }
  }

  assert {
    condition     = nonsensitive(azurerm_key_vault_secret.this["stored"].value) == "kept-in-state"
    error_message = "A secret in secret_values_in_state should be written through value."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["stored"].value_wo_version == null
    error_message = "A secret kept in state should have no value_wo_version (the provider takes it only with value_wo)."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["supplied"].value == null && azurerm_key_vault_secret.this["generated"].value == null
    error_message = "Secrets not in secret_values_in_state should not set value."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["supplied"].value_wo_version == 1 && azurerm_key_vault_secret.this["generated"].value_wo_version == 1
    error_message = "Write-only secrets should keep value_wo_version 1 by default."
  }

  assert {
    condition     = output.secrets["stored"].value_wo_version == null
    error_message = "The secrets output should read without being marked sensitive, with no version for a secret kept in state."
  }
}

# A timeout set on a secret reaches the resource; the keys left unset stay with the provider default.
run "timeouts_reach_secret" {
  command = plan

  variables {
    secrets = {
      timed = {
        generate = true
        timeouts = { create = "10m", delete = "15m" }
      }
    }
  }

  assert {
    condition     = azurerm_key_vault_secret.this["timed"].timeouts.create == "10m" && azurerm_key_vault_secret.this["timed"].timeouts.delete == "15m"
    error_message = "The secret's create and delete timeouts should reach the resource."
  }

  assert {
    condition     = azurerm_key_vault_secret.this["timed"].timeouts.read == null && azurerm_key_vault_secret.this["timed"].timeouts.update == null
    error_message = "Timeouts left unset should stay null, so the provider's defaults apply."
  }
}

# content_type and expiration_date are left unset by default (see the secrets description for why).
run "metadata_unset_by_default" {
  command = plan

  variables {
    secrets = { plain = { generate = true } }
  }

  assert {
    condition     = azurerm_key_vault_secret.this["plain"].content_type == null && azurerm_key_vault_secret.this["plain"].expiration_date == null
    error_message = "content_type and expiration_date should be unset unless the caller sets them."
  }
}

run "rejects_in_state_value_for_unknown_secret" {
  command = plan

  variables {
    secrets                = { known = { generate = true } }
    secret_values_in_state = { typo = "value" }
  }

  expect_failures = [var.secrets]
}

run "rejects_in_state_value_for_generated_secret" {
  command = plan

  variables {
    secrets                = { generated = { generate = true } }
    secret_values_in_state = { generated = "value" }
  }

  expect_failures = [var.secrets]
}

run "rejects_value_in_both_maps" {
  command = plan

  variables {
    secrets                = { both = {} }
    secret_values          = { both = "write-only" }
    secret_values_in_state = { both = "in-state" }
  }

  expect_failures = [var.secrets]
}

run "rejects_value_wo_version_on_secret_kept_in_state" {
  command = plan

  variables {
    secrets                = { stored = { value_wo_version = 2 } }
    secret_values_in_state = { stored = "in-state" }
  }

  expect_failures = [var.secrets]
}

# A non-generated secret with no value anywhere fails in the module rather than at the provider.
run "rejects_secret_without_value" {
  command = plan

  variables {
    secrets = { lonely = { content_type = "text/plain" } }
  }

  expect_failures = [var.secrets]
}

run "rejects_fractional_value_wo_version" {
  command = plan

  variables {
    secrets = { rotated = { generate = true, value_wo_version = 1.5 } }
  }

  expect_failures = [var.secrets]
}
