policytest {
  targets = ["keyvault_secret.policy.hcl"]
}

# What the module builds for a secret in secret_values, or with generate set to true.
resource "azurerm_key_vault_secret" "module_defaults" {
  attrs = {
    value            = null
    value_wo_version = 1
  }
}

resource "azurerm_key_vault_secret" "value_in_state" {
  expect_failure = true
  attrs = {
    value            = "example"
    value_wo_version = null
  }
}
