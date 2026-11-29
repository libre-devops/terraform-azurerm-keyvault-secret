<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Every feature of the module. A caller-supplied ephemeral value (from an `ephemeral "random_password"`
in the example, showing how to pass a value that never touches state), a value kept in state through
`secret_values_in_state` (from a managed `random_password`, whose result is in state already),
several generated secrets that exercise the generation controls (`length`, `special`,
`override_special`, and the `min_*` counts), a rotated secret via `value_wo_version`, plus
`content_type`, not-before / expiration dates, per-secret tags, and timeouts. Apart from the one kept
in state on purpose, no secret value is stored in state or printed in the plan. Run it with
`just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
