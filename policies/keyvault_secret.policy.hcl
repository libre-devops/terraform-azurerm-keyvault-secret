# This module keeps secret values out of Terraform state. In an HCP Terraform or Terraform Enterprise policy set this
# checks every azurerm_key_vault_secret in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_key_vault_secret" "value_kept_out_of_state" {
  enforcement_level = "advisory"

  enforce {
    # A plan never shows value_wo. The provider takes value_wo and value_wo_version only together, and
    # never with value, so a version says that the value is write-only.
    condition     = attrs.value_wo_version != null
    error_message = "Use value_wo and value_wo_version instead of value (secret_values or generate in the Libre DevOps module), so that the secret is not stored in Terraform state. Ignore this if the value is in state anyway, such as a key read from another resource."
  }
}
