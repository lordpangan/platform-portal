# platform-portal

This repo builds our own Backstage app and container image.

Backstage is a developer portal. It shows a catalog of what runs in the
cluster, and it has forms that open pull requests. Our portal is the front door
of the platform (see `platform-control-plane` ADR 0002).

Until now the cluster ran a prebuilt image, `ghcr.io/vrabbi/backstack-demo`. We
could not change its plugins or versions. We also need our own code soon:
sign-in rules and permission policies are code. So we build our own image.
The reasons are in `platform-control-plane`, `docs/adr/0012-own-backstage-image.md`.

## What lives where

| Thing | Where |
|---|---|
| App code, plugins, Dockerfile, CI | this repo |
| The real config (`appConfig`), secrets, Helm release | `platform-control-plane` (`ansible/roles/backstage/templates/backstage-values.yaml.j2`) |
| Our templates | `platform-gitops` (`definitions/*/backstage-template.yaml`) |

The `app-config.yaml` in this repo is for local `yarn start` only. It uses GitHub
sign-in and an in-memory database. It holds no real secret. In the cluster, the
Helm chart passes its own config file, and that file wins. When a plugin
changes a config key, change it in `platform-control-plane`, not here.

## Versions

- Backstage 1.57.0 (pinned in `backstage.json`).
- Node 24. The latest Backstage needs Node 24.15+ or 26.13+. It does not
  support Node 22.
- Yarn 4 (comes with the repo, in `.yarn/releases`).
- Frontend: the new frontend system, as `create-app` makes it. No plugin needed
  the legacy system.

## Plugins

Each plugin is here because the live config or a template uses it. The
permission framework stays as `create-app` ships it (allow all, and
`permission.enabled: false` in the cluster). Permission rules come later.

| Plugin | Why |
|---|---|
| Catalog, with the scaffolder entity model | The software catalog. |
| Scaffolder, GitHub module | Runs our templates and opens PRs (`publish:github:pull-request`). |
| Roadie scaffolder utils | Actions our templates use: `roadiehq:utils:jsonata`, `...:jsonata:yaml:transform`, `...:serialize:yaml`, `...:fs:write`. |
| TeraSky scaffolder utils | More scaffolder actions from TeraSky. |
| Search (catalog and TechDocs collators) | Search. The engine is in memory, no Postgres. |
| TechDocs | Docs from Markdown. The image holds `mkdocs-techdocs-core`, so `runIn: local` works. |
| Kubernetes (frontend and backend) | Shows cluster objects on a catalog page. |
| Auth: GitHub provider | GitHub sign-in only. The username must match a catalog `User`, or sign-in is refused. The edit flow also uses it to read claim files as the user. |
| TeraSky Kubernetes ingestor | Reads the cluster and fills the catalog with Crossplane XRs. |
| TeraSky Crossplane resources (frontend and backend) | Shows the Crossplane resource tree for an XR. |
| TeraSky Kyverno policy reports (frontend and backend) | Shows Kyverno policy results for an entity. |
| TeraSky GitOps manifest updater (frontend) | The form widget `GitOpsManifestUpdater` in our `update-claim` template. |
| Red Hat Argo CD (frontend and backend) | Shows the Argo CD app for an entity. |

Dropped from the old image: `ai-rules`, `mcp-actions`, and the Postgres search
engine. Also removed from the new app: the `create-app` example catalog and
example template.

The frontend finds its plugins on its own (`app.packages: all` in the config).
Adding a frontend plugin means adding it to `packages/app/package.json`. Adding
a backend plugin also needs one `backend.add(...)` line in
`packages/backend/src/index.ts`.

## Run it locally

Use devbox. It gives you Node 24 and Yarn. Do not use a host Node.

```sh
devbox run -- yarn install
export AUTH_GITHUB_CLIENT_ID=...       # the login GitHub App; never commit these
export AUTH_GITHUB_CLIENT_SECRET=...
devbox run -- yarn start
```

Open http://localhost:3000. The backend listens on 7007.

Sign in with GitHub. Use the login app (`vault_github_oauth_client_*` in the
control-plane vault), not `backstack`, which opens PRs. Its callback is
`http://localhost:7007/api/auth/github/handler/frame`, so it works locally too.
Your GitHub username must be a `User` in `examples/org.yaml`; `memberOf` sets
your team. Any other name is refused.

Checks, as CI runs them:

```sh
devbox run -- yarn tsc
devbox run -- yarn lint:all
CI=true devbox run -- yarn test
devbox run -- yarn build:backend
```

Build the image on your machine (it builds for your own CPU):

```sh
docker build -f packages/backend/Dockerfile -t platform-portal:local .
```

The image runs as the non-root `node` user and listens on port 7007. Its
`WORKDIR` is `/app`, and `node packages/backend` starts it. The Helm chart
relies on both. The chart adds its own `--config` argument.

## How a release works

Every merge to `main` can make a release by itself. No one tags by hand.

Example: you merge a PR that fixes a bug. The last tag is `v0.1.0`. CI picks
`0.1.1`, builds the image for `linux/amd64`, and pushes it as
`ghcr.io/lordpangan/platform-portal:0.1.1`. Then CI creates the tag `v0.1.1`
and a GitHub release with generated notes.

Rules:

- Change `main` through a PR only. A direct push to `main` is not allowed.
- Pull requests build and test only. They push no image.
- The first merge makes `0.1.0`, whatever the labels are.
- The default bump is patch (`0.1.1`).
- Add the PR label `minor` for a minor bump (`0.2.0`).
- Add the PR label `major` for a major bump (`1.0.0`). If a PR has both, `major` wins.
- The labels `major` and `minor` must exist in the repo. Create them once.
- Applying the right label is the author's job. CI trusts the label. It does
  not check it.
- Some files cannot change the image: any `*.md` file, `docs/**`, `.github/**`,
  `devbox.json` and `devbox.lock`. If a merge changes only these, CI makes no
  release. Those changes ship with the next release.
- CI makes one release at a time.
- CI creates the tag only after the image push works. If the push fails, there
  is no tag, and a re-run can use the same version.
- A version is never reused. A tag and its image are immutable.
- There is no `latest` tag and no sha tag.
- The image is public. It holds no secret.

What the numbers mean:

- Minor (`0.2.0`, below 1.0): a Backstage upgrade, or a plugin added or removed.
- Patch (`0.1.1`): a fix.
- `1.0.0`: when sign-in and permissions land.

The decision logic is in `.github/scripts/next-version.sh`. Test it with
`bash .github/scripts/test-next-version.sh`.

The release job in `.github/workflows/ci.yml` runs on a push to `main`. The PR
job is named `build`. Use that name as the required check.

After the release, set `backstage_image_tag` in `platform-control-plane`
(`ansible/group_vars/all/main.yml`), and set `backstage_image_repository` to
`lordpangan/platform-portal`. Then apply, as usual.

## Roll back

Set `backstage_image_tag` to the old version and apply again. Old tags stay in
the registry. A config key that changed between versions may also need a
change in `platform-control-plane`.

## Upgrade Backstage

1. Run `devbox run -- yarn backstage-cli versions:bump`.
2. Run the checks above.
3. Read the release notes for changed config keys. Update the Helm values in
   `platform-control-plane` in the same change.
4. Merge the PR with the `minor` label.
