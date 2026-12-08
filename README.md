# GitHub Actions templates

This public repository is the source of truth for reusable workflows and
composite actions used across SkullNetwork and Airsoft Extremadura repositories.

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
Keep caller credentials in the consumer repositories. The `GITHUB_TOKEN` is
passed under the non-reserved `CALLER_GITHUB_TOKEN` secret name.

The Release workflow uses a dedicated GitHub App token only when releasing this
repository, so it can bypass the organization ruleset without granting that
bypass to every workflow. Install the App only on `SkullNetwork/templates`,
grant it `Contents`, `Issues`, and `Pull requests` write permissions, add it to
the ruleset bypass list with **Always allow**, and configure the repository
Actions variable `RELEASE_APP_CLIENT_ID` and secret
`RELEASE_APP_PRIVATE_KEY`. Calls from consumer repositories continue to use
their `CALLER_GITHUB_TOKEN`; they do not need the App private key.

The callers reference the movable `stable` tag. After testing a release, run the
Release workflow in this repository and promote the latest release, `main`, or a
custom tag/SHA to `stable`. On first setup, choose `main` to create the tag.
All reusable workflows and composite-action calls also use `@stable`, so they
move together.

Manual runs from consumer repositories continue to run semantic-release. Only a
manual run of the Release workflow in `SkullNetwork/templates` promotes `stable`.

## Workflows

- `release.yml`
- `cloudflare-deploy.yml` — deploys Workers and/or Pages with Wrangler
- `front-validate.yml` — runs ESLint and Gitleaks, with optional TypeScript
  checks, on pull requests
- `gitleaks.yml` — scans each push to `main` and each pull request
- `cloudflare-pages-security-audit.yml` — reusable Cloudflare Pages audit
- `ai-seo.yml`
- `terraform.yml`
- `terraform-validate.yml`
- `terraform-state-upload.yml`

`cloudflare-pages-security-audit.yml` expects a `targets` JSON array containing
each `url`, `host`, and optional `canonical_url`. The caller defines its own
domains; each full HTTPS URL is passed to Mozilla Observatory and TLS checks use
the pinned `drwetter/testssl.sh:3.2` image. The consolidated workflow summary
includes each scanner's status and results.
testssl findings are rendered as readable tables; findings with severity LOW or
higher fail the audit. The full JSON and log remain available in the uploaded
artifacts, and scanner errors remain failures even when a partial report exists.

`cloudflare-deploy.yml` is called with `worker_config` for a Worker, `pages_project`
for Pages, or both. It uses the caller repository's `CLOUDFLARE_API_TOKEN` secret
and optional `CLOUDFLARE_ACCOUNT_ID` variable.

`front-validate.yml` expects an npm lockfile and a `lint` script. ESLint,
Gitleaks, and the optional TypeScript check run in parallel. Set its `typecheck`
input to `true` to also run `npm run typecheck`. On pull requests it updates a
single comment with the check results.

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
