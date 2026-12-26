<picture><source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.png"><img src="assets/banner.png" alt=".github, templates and shared workflows" width="100%"></picture>

## What it is

The public face of the 00b5e2 organisation on GitHub. It holds no code:

- `profile/`: the organisation page everyone sees at github.com/00b5e2.
- `.github/ISSUE_TEMPLATE/` and `.github/pull_request_template.md`: the issue and pull request templates every repo uses.
- `.github/workflows/`: the shared workflows every repo calls.
- `scripts/`: what those workflows run, and what a laptop runs.
- `renovate-config.json`: the Renovate preset every repo extends.
- `SECURITY.md`: how to report a security problem.

It is public only because GitHub applies the templates of a `.github` repo to the whole organisation when that repo is public.

## The shared workflows

Each one reports a single check, `ci / build`, when the caller names its job `ci`.

| workflow | for | what it does |
| --- | --- | --- |
| `go.yml` | engine, api, cli | gofmt, go vet, go test with the race detector, go build |
| `node.yml` | brand, emails, login, dash, admin, landing, docs | pnpm install, then lint, typecheck, test and build when the script exists; with `browser: true`, the Playwright tests when a screen changes |
| `container.yml` | everything that ships an image | joins the tailnet as `tag:runner-00b5e2`, pushes `<registry>/<repo>:<commit sha>` and prints the command that proposes it in infra; a person runs it |
| `lint.yml` | .github, .github-private, infra | actionlint, and no middle dots or long dashes |

A repo calls them like this:

```yaml
name: ci
on:
  pull_request:
    paths-ignore: ["*.md", "renovate.json"]
  push:
    branches: [main]
    paths-ignore: ["*.md", "renovate.json", ".github/**"]
permissions:
  contents: read
  packages: read
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  ci:
    if: github.event_name == 'pull_request'
    uses: 00b5e2/.github/.github/workflows/node.yml@main
    with:
      browser: true
  image:
    if: github.event_name == 'push'
    uses: 00b5e2/.github/.github/workflows/container.yml@main
    secrets: inherit
```

Minutes are limited, so main does not repeat the checks of its pull request, and browser tests share the job, the install and the build with the rest.

## On a laptop

The workflows only prepare the runner; the work is in `scripts/`, so it can be done without Actions:

```sh
scripts/ci-local.sh ../dash            # what CI checks, on a clean copy of the last commit
scripts/ci-local.sh --status ../dash   # and publish the result on that commit, as "ci-local"
scripts/push-image.sh ../dash          # build main, push it, print the command for infra
```

Several `ci-local.sh` can run at once. The browser tests of one repository wait for each other; a test database is a container with its own port.

`push-image.sh` needs `ssh 00b5e2`; the registry password stays on the machine, which writes down each image and digest in `/var/lib/00b5e2/images-pushed`. infra only accepts an image that a run or that file names. Publishing infra by hand is `scripts/publish.sh` in infra.

Every image carries its build provenance, in CI and by hand: `docker buildx imagetools inspect <image> --format '{{json .Provenance}}'`. It is `mode=min`, because `max` also publishes the values of the build arguments. It is not signed: it says how the image was built, it does not prove it.

`container.yml` needs these at the organisation level: the secrets `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` and `REGISTRY_PASSWORD` (this one only for the repositories that push an image), and the variables `REGISTRY_HOST` and `REGISTRY_USER`. The registry only answers inside the tailnet, and the Tailscale policy lets `tag:runner-00b5e2` reach it on tcp 5000 and nothing else.

## How it ships

A change here is a pull request with its issue, like everywhere else. The workflows are called at `@main`, so a merge reaches every repo on its next run.

<sub>Copyright 00b5e2. All rights reserved.</sub>
