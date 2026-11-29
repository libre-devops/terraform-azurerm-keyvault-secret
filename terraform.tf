terraform {
  # 1.11 is the floor for write-only arguments (value_wo) and ephemeral values.
  required_version = ">= 1.11.0, < 2.0.0"

  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
      # Every azurerm_key_vault_secret argument the module sets, value_wo included, is in 5.0.0.
      version = ">= 5.0.0, < 6.0.0"
    }
    random = {
      source = "hashicorp/random"
      # 3.7.0 is where the random provider gained the ephemeral random_password resource.
      version = ">= 3.7.0, < 4.0.0"
    }
  }
}
