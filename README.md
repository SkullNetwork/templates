# GitHub Actions templates

This public repository is the source of truth for the reusable workflows and
composite actions used by the Airsoft Extremadura repositories.

## Calling a reusable workflow

Keep only the event triggers, permissions, workflow call, and required secrets in
each consumer repository:

```yaml
jobs:
  validate:
    uses: SkullNetwork/templates/.github/workflows/terraform-validate.yml@stable
    secrets:
      CALLER_GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
      TF_STATE_ENCRYPTION_KEY: ${{ secrets.TF_STATE_ENCRYPTION_KEY }}
      CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
```

Because callers and this repository are in different organizations, pass secrets
explicitly; `secrets: inherit` is limited to the same organization or enterprise.
Keep credentials in the consumer repositories, not here. The `GITHUB_TOKEN`
is passed under the non-reserved `CALLER_GITHUB_TOKEN` secret name.

The callers reference the movable `stable` tag. After testing a release, run the
Release workflow in this repository and promote the latest release, `main`, or a
custom tag/SHA to `stable`. On first setup, choose `main` to create the tag.
All reusable workflows and composite-action calls also use `@stable`, so they
move together.

Manual runs from consumer repositories continue to run semantic-release. Only a
manual run of the Release workflow in `SkullNetwork/templates` promotes `stable`.

## Workflows

- `release.yml`
- `gitleaks.yml` — scans each push to `main` and each pull request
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
- `gitleaks` — scans Git history; accepts optional `log-opts` to limit the commit range

To reuse the Gitleaks action in another workflow, check out the repository with
full history and reference `stable` after promoting a release that includes it:

```yaml
- uses: actions/checkout@v6
  with:
    fetch-depth: 0
- uses: SkullNetwork/templates/.github/actions/gitleaks@stable
  with:
    log-opts: ${{ github.event.before }}..${{ github.sha }}
```

`log-opts` is optional; when omitted, Gitleaks scans the full Git history. The
action uses a version-pinned Gitleaks CLI image and requires a Docker-capable
runner.
