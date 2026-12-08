# GitHub Actions templates

This public repository is the source of truth for the reusable workflows and
composite actions used by the Airsoft Extremadura repositories.

## Calling a reusable workflow

Keep only the event triggers, permissions, workflow call, and required secrets in
each consumer repository:

```yaml
jobs:
  validate:
    uses: SkullNetwork/templates/.github/workflows/terraform-validate.yml@v1.0.0
    secrets:
      CALLER_GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
      TF_STATE_ENCRYPTION_KEY: ${{ secrets.TF_STATE_ENCRYPTION_KEY }}
      CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
```

Because callers and this repository are in different organizations, pass secrets
explicitly; `secrets: inherit` is limited to the same organization or enterprise.
Keep credentials in the consumer repositories, not here. The `GITHUB_TOKEN`
is passed under the non-reserved `CALLER_GITHUB_TOKEN` secret name.

The callers pin the reusable workflows to a release tag. Upgrade the tag in each
consumer when adopting a new release. The reusable workflows currently reference
composite actions at `@main`, so those action implementations can still change
independently of the pinned workflow tag.

## Shared workflows

- `release.yml`
- `security-audit.yml`
- `ai-seo.yml`
- `terraform.yml`
- `terraform-validate.yml`
- `terraform-state-upload.yml`

## Shared composite actions

- `validate-headers`
- `check-live-security`
- `ai-seo`
- `terraform-format-plan`
