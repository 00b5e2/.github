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

**The same in every surface.** [docs/parity.md](docs/parity.md) says what the console, the CLI and the MCP do of the api. `scripts/parity.py` makes it from the `surface.json` that the tests of each repository write from its code, and fails when one lacks something without a written reason. `ci-local.sh` runs it against the branch with the same name in the other repositories, or their main; `push-image.sh`, against main. On a checkout without a branch it takes the pushed branch of that commit, or the one in `PARITY_BRANCH`. A release made by GitHub (`RELEASE_VIA=here`) is not looked at. So a new function has one branch name everywhere, and its merges go together. For a repair that cannot wait: `PARITY_SKIP="why" scripts/push-image.sh`.

`push-image.sh` needs `ssh 00b5e2`; the registry password stays on the machine, which writes down each image and digest in `/var/lib/00b5e2/images-pushed`. infra only accepts an image that a run or that file names. Publishing infra by hand is `scripts/publish.sh` in infra.

Every image carries its build provenance, in CI and by hand: `docker buildx imagetools inspect <image> --format '{{json .Provenance}}'`. It is `mode=min`, because `max` also publishes the values of the build arguments. It is not signed: it says how the image was built, it does not prove it.

### The key of the server actions

dash, login, landing and admin are Next.js sites. Next.js makes the name of each server action from a key and, without one, makes the key up in every build. Then a page that is open while a version changes sends a name that the new server does not know, and what was written is lost. So each site has one key, the same in every release:

```sh
scripts/site-key.sh make dash login landing admin   # once; it never replaces one
scripts/site-key.sh check dash                      # is it there, and its fingerprint
scripts/site-key.sh rotate dash                     # a new one, from the next release
```

- **Where it is.** In the Keychain, account `00b5e2`, `server-actions-key-<site>`. `push-image.sh` gives it to the build as a secret. It is never shown: the logs have its fingerprint, the first 12 characters of a hash. A Dockerfile that asks for the secret is what makes a site need a key, and it also needs `ARG SERVER_ACTIONS_FINGERPRINT`, because Docker does not look at secrets to reuse a layer.
- **Without it.** Nothing is built to push, and it says how to make it. `ci-local.sh` and `--build-only` make one up, because that image goes nowhere. Outside Docker, `pnpm build` makes up its own as always.
- **In CI.** It is the secret `SERVER_ACTIONS_KEY` of each repository. It has to be the same key: `security find-generic-password -a 00b5e2 -s server-actions-key-dash -w | gh secret set SERVER_ACTIONS_KEY -R 00b5e2/dash`. These images do not go to the cache of Actions, because its layers have the key.
- **What it opens.** Next.js reads the key from two files of the server, so whoever can read the image can read it, as they could read the one that was made up. With it they can read and write what an action carries inside, when it is a function in a page that uses values of that page. Today no action of the four carries anything. It does not open an account, a session, a cookie or data, and every action still does its own checks. So: **an action never trusts what it carries**. Send an id and check it again.
- **When to rotate.** When somebody who should not have it could read an image, the Keychain or the secret in CI, or when a computer with it is lost. Not on a date: it opens nothing by itself. Then publish the site, and change the secret in CI if it is there.
- **If it is lost.** `make` it again. A rotation and a loss cost the same: the forms that are open at the next release are lost once. So does the first release with a key.
- **What it does not cover.** The name also comes from the file and the name of the action. When one moves or is renamed, or takes other fields, think of the pages that are open: keep the old one for one release.

`test/open-forms.sh` publishes three versions of a small site to a throwaway registry and sends forms from one to another.

`container.yml` needs these at the organisation level: the secrets `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` and `REGISTRY_PASSWORD` (this one only for the repositories that push an image), and the variables `REGISTRY_HOST` and `REGISTRY_USER`. The registry only answers inside the tailnet, and the Tailscale policy lets `tag:runner-00b5e2` reach it on tcp 5000 and nothing else.

## How it ships

A change here is a pull request with its issue, like everywhere else. The workflows are called at `@main`, so a merge reaches every repo on its next run.

<sub>Copyright 00b5e2. All rights reserved.</sub>
