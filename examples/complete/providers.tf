provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default. The vault and its secrets need this one;
  # the resource group needs none.
  resource_providers_to_register = ["Microsoft.KeyVault"]

  storage_use_azuread = true
  use_oidc            = true
}
