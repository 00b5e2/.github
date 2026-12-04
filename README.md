<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.png">
  <img src="assets/banner-light.png" alt=".github, templates and shared workflows" width="100%">
</picture>

## What it is

The public face of the 00b5e2 organisation on GitHub. It holds no code:

- `profile/`: the organisation page everyone sees at github.com/00b5e2.
- `.github/ISSUE_TEMPLATE/` and `.github/pull_request_template.md`: the issue and pull request templates every repo uses.
- `.github/workflows/`: the shared workflows every repo calls.
- `renovate-config.json`: the Renovate preset every repo extends.
- `SECURITY.md`: how to report a security problem.

It is public only because GitHub applies the templates of a `.github` repo to the whole organisation when that repo is public.

## The shared workflows

Each one reports a single check, `ci / build`, when the caller names its job `ci`.

| workflow | for | what it does |
| --- | --- | --- |
| `go.yml` | engine, api, cli | gofmt, go vet, go test with the race detector, go build |
| `node.yml` | brand, emails, login, dash, admin, landing, docs | pnpm install, then lint, typecheck, test and build when the script exists |
| `container.yml` | everything that ships an image | joins the tailnet as `tag:runner-00b5e2`, pushes `<registry>/<repo>:<commit sha>` |
| `lint.yml` | .github, .github-private, infra | actionlint, and no middle dots or long dashes |

A repo calls them like this:

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main]
permissions:
  contents: read
  packages: read
jobs:
  ci:
    uses: 00b5e2/.github/.github/workflows/go.yml@main
  image:
    if: github.event_name == 'push'
    needs: ci
    uses: 00b5e2/.github/.github/workflows/container.yml@main
    secrets: inherit
```

`container.yml` needs these at the organisation level: the secrets `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` and `REGISTRY_PASSWORD`, and the variables `REGISTRY_HOST` and `REGISTRY_USER`. The registry only answers inside the tailnet, and the Tailscale policy lets `tag:runner-00b5e2` reach it on tcp 5000 and nothing else.

## How it ships

A change here is a pull request with its issue, like everywhere else. The workflows are called at `@main`, so a merge reaches every repo on its next run.

<sub>Copyright 00b5e2. All rights reserved.</sub>
