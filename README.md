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
  workflow_dispatch:
  pull_request:
    types: [opened, synchronize, reopened, labeled]
permissions:
  contents: read
  packages: read
concurrency:
  # A run that another label starts does nothing, and never cancels one that works.
  group: "ci-${{ github.event_name }}-${{ github.ref }}${{ github.event.action == 'labeled' && github.event.label.name != 'ci: github' && '-label' || '' }}"
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  ci:
    uses: 00b5e2/.github/.github/workflows/node.yml@main
    with:
      browser: true
```

Minutes are limited, so main does not repeat the checks of its pull request, and browser tests share the job, the install and the build with the rest.

### Images are made when they are going to be published

A merge makes no image. It made one each time, and most were never published. The head of `container.yml` has the `image.yml` that api, cli, docs, emails and engine have; whoever publishes starts it, with `gh workflow run image.yml -R 00b5e2/<repo> --ref main`, and the run ends with the command for infra. dash, login, landing and admin need the key of the site, so they are made on a laptop with `scripts/push-image.sh`.

`image.yml` takes no text, no branch and no commit. `scripts/image-origin.sh` of infra believes its log because it can only build what is in main.

### Pull requests are checked here only when asked

What decides a merge is `ci-local`, that a laptop publishes on the commit. The checks of a pull request repeat it, and they were more than nine of every ten minutes. So in a private repository they wait to be asked; the images that are published and the labs of engine and infra keep the minutes.

- **To ask for them:** put the label `ci: github` on the pull request. From then on each push to it is checked. Or by hand, on any branch: `gh workflow run ci.yml -R 00b5e2/<repo> --ref <branch>`.
- **A job that is not asked for is skipped, and GitHub counts that as passed.** So a required check never waits for ever. It is done with `if:` on the job; do not do it with `paths-ignore` or `types`, because a workflow that does not start leaves a required check waiting. And do not read a skipped check as a proof: look at `ci-local`.
- **To put it back:** delete the `if:` of the jobs in `go.yml`, `node.yml`, `lint.yml` and `container.yml`, and in the `ci.yml` of each repository the `if:` of its own jobs. The first part alone brings back most of it, in every repository at once.

Bots open their pull requests once a week (`renovate-config.json`).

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
