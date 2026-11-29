variable "key_vault_id" {
  description = "The id of the Key Vault the secrets are written into. Parsed for the vault name in outputs."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("/providers/Microsoft.KeyVault/vaults/", var.key_vault_id))
    error_message = "key_vault_id must be an azurerm_key_vault resource id (/.../providers/Microsoft.KeyVault/vaults/<name>)."
  }
}

variable "secret_values" {
  description = <<DESC
The values for non-generated secrets that stay out of state, keyed by the same secret name used in
`secrets`. This is the default way to supply a value. This variable is ephemeral: its values are used
only during the run, written through the provider's write-only `value_wo`, and never stored in plan or
state. Supply it from an ephemeral source (an ephemeral variable or resource) so the plaintext never
touches disk. A name goes in this map or in `secret_values_in_state`, not both.
DESC

  type      = map(string)
  default   = {}
  ephemeral = true
}

variable "secret_values_in_state" {
  description = <<DESC
Values for non-generated secrets that are written through the provider's `value` argument instead, so
they are kept in Terraform state (marked sensitive), keyed by the same secret name used in `secrets`.
Anyone who can read the state can read these values. In return Terraform reads the value back on
every refresh, so a change here, or to the secret in the vault outside Terraform, is planned and
written as a new version without a `value_wo_version` bump. Use it for a value that is in state
already (for example an access key or connection string taken from another resource), where keeping
it out of this state gains nothing and following it automatically matters; use `secret_values`
otherwise. A name goes in this map or in `secret_values`, not both, and not for a generated secret.
DESC

  type      = map(string)
  default   = {}
  nullable  = false
  sensitive = true
}

variable "secrets" {
  description = <<DESC
The secrets to write, keyed by secret name. This map holds only non-sensitive metadata: the secret
value is never taken here. Each secret takes its value from exactly one source:

- `generate = true`: the module generates the value with an ephemeral random_password (never stored).
- otherwise, the ephemeral `secret_values` variable, keyed by the same secret name (the default:
  written through the write-only `value_wo`, never stored in state),
- or the sensitive `secret_values_in_state` variable, when the value should be kept in state and
  followed automatically (written through `value`).

A write-only value is not tracked in state, so Terraform cannot detect a change to it on its own:
bump `value_wo_version` to rotate the secret (for a generated secret this writes a freshly generated
value). It defaults to 1 for write-only secrets and must be left unset for a secret in
`secret_values_in_state`, whose changes Terraform detects itself.

`content_type` and `expiration_date` default to unset, as in the provider. Content type is a free-text
hint Key Vault never acts on, and any default would be a guess at what the value is. Key Vault treats
expiry as informational (a get still returns an expired secret), and no fixed default date suits
every secret, so set `expiration_date` (RFC 3339) where you rotate on a schedule; CIS asks for one on
every secret.

`timeouts` sets the secret's create, read, update and delete timeouts (for example "10m"). Each key
left unset uses the provider's default.
DESC

  type = map(object({
    value_wo_version = optional(number)
    content_type     = optional(string)
    expiration_date  = optional(string)
    not_before_date  = optional(string)
    tags             = optional(map(string))

    # Generation controls (used only when generate = true).
    generate         = optional(bool, false)
    length           = optional(number, 32)
    special          = optional(bool, true)
    override_special = optional(string)
    min_lower        = optional(number, 0)
    min_upper        = optional(number, 0)
    min_numeric      = optional(number, 0)
    min_special      = optional(number, 0)

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.secrets) : can(regex("^[0-9a-zA-Z-]{1,127}$", name))])
    error_message = "Each secret name (map key) must be 1 to 127 characters of letters, digits, and dashes only."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.value_wo_version == null ? true : (s.value_wo_version >= 1 && floor(s.value_wo_version) == s.value_wo_version)])
    error_message = "value_wo_version must be a whole number of at least 1 (start at 1 and increment to rotate)."
  }

  # The checks that span secrets, secret_values and secret_values_in_state live here only: Terraform
  # orders validations after the variables they read, so checks on both sides would form a cycle.
  validation {
    condition     = alltrue([for name in nonsensitive(keys(var.secret_values_in_state)) : contains(keys(var.secrets), name)])
    error_message = "Every name in secret_values_in_state must be a secret in secrets."
  }

  validation {
    condition     = alltrue([for name in nonsensitive(keys(var.secret_values_in_state)) : !try(var.secrets[name].generate, false)])
    error_message = "A generated secret (generate = true) takes no value from secret_values_in_state: its value is ephemeral, so it can only be written through value_wo."
  }

  validation {
    condition     = alltrue([for name in keys(var.secrets) : !(contains(keys(var.secret_values), name) && contains(nonsensitive(keys(var.secret_values_in_state)), name))])
    error_message = "A secret name may be in secret_values (write-only, kept out of state) or secret_values_in_state (kept in state), not both."
  }

  validation {
    condition     = alltrue([for name, s in var.secrets : s.value_wo_version == null || !contains(nonsensitive(keys(var.secret_values_in_state)), name)])
    error_message = "value_wo_version applies only to write-only secrets: leave it unset for a secret in secret_values_in_state, whose value changes Terraform detects itself."
  }

  validation {
    condition     = alltrue([for name, s in var.secrets : s.generate || contains(keys(var.secret_values), name) || contains(nonsensitive(keys(var.secret_values_in_state)), name)])
    error_message = "Each secret needs a value: set generate = true, or give its name a value in secret_values (write-only) or secret_values_in_state (kept in state)."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !s.generate || s.length >= 1])
    error_message = "A generated secret needs length >= 1."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !s.generate || (s.min_lower + s.min_upper + s.min_numeric + s.min_special) <= s.length])
    error_message = "For a generated secret, min_lower + min_upper + min_numeric + min_special must not exceed length."
  }
}

variable "tags" {
  description = "Tags applied to every secret (merged with any per-secret tags)."
  type        = map(string)
  default     = {}
}
