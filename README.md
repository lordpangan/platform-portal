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
`permission.enabled: false` in the cluster). The permission rules are designed
but off: see [Permissions (designed, off)](#permissions-designed-off).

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

## Permissions (designed, off)

Nothing in this section is built into the image yet. `permission.enabled` stays
`false`, and the allow-all policy stays loaded. It has never run in the
cluster. The decision and the reasons are in
[platform-control-plane ADR 0015](https://github.com/lordpangan/platform-control-plane/blob/main/docs/adr/0015-access-and-approval-framework.md).

Why off: there is one GitHub account. There is no second user, so a rule
cannot be shown to work for a real person. Turn it on when a second real user
joins or the repos move to a GitHub organization.

### The rules

Example first: `team-a-dev` opens the portal. The catalog lists its own VPC and
EKS (project `team-a`). It does not list `team-b`'s. It lists every Template.
It can run "Create a Network" for `team-a/dev`. For `team-b/dev` the run fails
at the first step.

| Action | `platform` | A project owner team (`team-a`) |
|---|---|---|
| See entities | all | shared kinds, and entities it owns |
| Edit, delete, refresh an entity | all | entities it owns |
| Run a create template | any project (`atlas/prd` too) | its own project only |
| Run the edit template | any claim | claims in its own project only |
| Read its own scaffolder runs | all | its own runs |
| Crossplane and Kyverno views | all | allowed, no owner check (accepted gap, see below) |
| Catalog locations, template management | all | refused |
| Anything not listed | all | refused |

**Shared kinds:** `Template`, `API`, `Group`, `User`, `System` and
`Location`. Why each one is shared:

| Kind | Why every user can read it |
|---|---|
| `Template` | The create and edit forms are Templates. No read, no form. |
| `API` | The edit form reads its fields from an `API` entity. |
| `Group`, `User` | Owner links need them. Sign-in needs the `User`. |
| `System` | The ingestor puts every claim in a `System` named after its cluster. It holds no claim data. |
| `Location` | Says where catalog files come from. |

`Component` and `Resource` are not shared. Claims and their composed objects
are those kinds, so owner rules apply to them.

How a rule works. A **permission** is a named action, such as
`catalog.entity.read`. The **policy** answers ALLOW, DENY or CONDITIONAL for
each one. CONDITIONAL means "yes, if the entity matches". The catalog applies
the condition to each entity. That is how `team-a` sees only its own.

The Crossplane and Kyverno plugins use plain permissions
(`crossplane.*`, `kyverno.*`). They carry no entity, so the policy cannot check
an owner. The plugin pages sit on an entity page, and the catalog already hides
that page. But a direct call to the plugin's backend API is not checked by
owner. So a team can read another team's status (resource tree, Ready, policy
results). This is an accepted gap (ADR 0015): read-only, no secrets, and teams
need these views for their own claims. The policy refuses the cluster-wide
lists (`crossplane.managed-resource-definitions.*`).

Both plugins read a frontend flag. In the Helm values the keys are
`crossplane.enablePermissions` and `kyverno.enablePermissions`. They are
`false` today. They are in
`platform-control-plane/ansible/roles/backstage/templates/backstage-values.yaml.j2`.

### Request only into your own project

The `target` field of a create template is a fixed list
(`enum: [atlas/prd, team-a/dev, team-b/dev]`). A permission cannot filter a
fixed list. So the check is a scaffolder action, `meridian:check-project`. It
runs as the first step of both create templates and the edit template. It fails
the run when the signed-in user is not in the project's owner group.
`platform` may use every project.

The action reads the owner from the cluster: the `terasky.backstage.io/owner`
annotation on the project's namespace (ADR 0014). Example: project `team-a`,
namespace `team-a`, owner `group:default/team-a`. The annotation comes from
`infra-requests/<project>/<env>/namespace.yaml` in platform-gitops, through
Argo CD. So the owner has one source, and the catalog reads the same one
(`inheritOwnerFromNamespace`). No config copy.

Backstage's service account can already read namespaces (control-plane
`backstage-rbac.yaml.j2`). A missing namespace or a missing owner fails the run
for everyone, so a new project works only after Argo CD syncs it.

Optional, not built: a form field that shows only the user's projects. It would
read the owners through a small backend endpoint and the user's groups, and
filter the list. It is only comfort. The action is the guard.

### What to build

All code goes in `packages/backend/src/meridian/`.

1. **`permissionPolicy.ts`**: a backend module for the `permission` plugin
   (`policyExtensionPoint`). It implements `PermissionPolicy`:
   - user in `group:default/platform`: ALLOW everything;
   - catalog read: CONDITIONAL, `isEntityKind(shared kinds)` or `isEntityOwner`;
   - catalog delete and refresh: CONDITIONAL, `isEntityOwner`;
   - scaffolder run: ALLOW (the action checks the project);
   - scaffolder task read and cancel: CONDITIONAL, `isTaskOwner`;
   - `crossplane.*` and `kyverno.*` views: ALLOW, except
     `crossplane.managed-resource-definitions.*`: DENY;
   - catalog location create, template management, anything else: DENY;
   - no user: DENY.
2. **`checkProjectAction.ts`**: a scaffolder backend module with action
   `meridian:check-project` (input `project`). It reads the user's groups from
   `ctx.user.entity` (`memberOf` relations and `spec.memberOf`, not nested
   groups). It gets the project's namespace from the Kubernetes API and reads
   its `terasky.backstage.io/owner` annotation. It fails the run if the
   namespace or the annotation is missing, or if the user is in neither the
   owner group nor `platform`. Unverified: whether it can reuse Backstage's
   Kubernetes connection or needs its own client (`@kubernetes/client-node`,
   in-cluster config). Decide this first.
3. **Tests** for both, with fake users `platform-admin`, `team-a-dev`,
   `team-b-dev`:

| User | Case | Expected |
|---|---|---|
| `platform-admin` | read, delete, location create, template management | ALLOW |
| `team-a-dev` | read an entity | CONDITIONAL: shared kinds, or owner `team-a` |
| `team-a-dev` | delete, refresh | CONDITIONAL: owner only |
| `team-a-dev` | start a run / read a run | ALLOW / CONDITIONAL: own runs |
| `team-a-dev` | template management, location create | DENY |
| any team user | `crossplane.overview.view` / MRD list | ALLOW / DENY |
| `team-b-dev` | unknown permission | DENY |
| no user | read an entity | DENY |
| action | `team-a` into `team-a` / `team-b` / `atlas` | pass / fail / fail |
| action | `platform` anywhere; namespace or owner missing | pass; fail for everyone |

Not covered by unit tests: the catalog applying a CONDITIONAL decision to a
list, and the action inside a real template. Check those live.

### Wire it in

- `packages/backend/src/index.ts`: add the two modules after
  `plugin-permission-backend`. Remove
  `plugin-permission-backend-module-allow-all-policy` and its dependency.
- `packages/backend/package.json`: declare the new imports (lint fails
  without them; they are already in the lock file):
  `@backstage/backend-plugin-api`, `catalog-model`, `errors`,
  `plugin-catalog-common`, `plugin-scaffolder-common`, `plugin-scaffolder-node`.
- Config, on switch-on: set `permission.enabled`,
  `crossplane.enablePermissions` and `kyverno.enablePermissions` to `true` in
  control-plane `backstage-values.yaml.j2` (and `permission.enabled` in
  `app-config.yaml` for local runs).
- platform-gitops templates: add `meridian:check-project` as the first step.
  - Create templates: `project` = the part of `target` before `/`.
  - Edit template (`update-claim`): `project` = the namespace of the entity
    ref (`parseEntityRef`, `pick('namespace')`; not run yet, test with a dry
    run).
  - Merge only after the image with the action is live, or Backstage shows
    "action not found".

### Apply

1. Merge the code with the `minor` label. `permission.enabled` is still
   `false`, so nothing changes. Wait for the release.
2. In platform-control-plane, set `backstage_image_tag` to the new version.
   Run the backstage role (you run it, not Claude). The action is now live.
3. Merge the template changes in platform-gitops. The action now guards every
   run, even with permissions off.
4. Set the three flags to `true` in `backstage-values.yaml.j2`. Run the role
   again.
5. Check it live (below).

Roll back: set the three flags to `false` and run the role again. If the
action blocks runs (for example, a namespace has no owner), also revert the
template changes in platform-gitops.

### Check it live

With one GitHub account, act as each team in turn.

1. Set your user's `memberOf` to `[team-a]` in `backstage-values.yaml.j2`. Run
   the role. Restart the Backstage pod (the catalog is in memory).
2. Sign in again (groups are read at login).
3. Catalog: you see `team-a` claims and the shared kinds, not `team-b`'s VPC.
   Search does not find it. Its URL shows "not found".
4. "Create a Network" into `team-a/dev` runs. Into `team-b/dev` it fails at
   "Check the project".
5. Set `memberOf` to `[platform]`, run the role, restart, sign in again. You see all, and
   `atlas/prd` works.
6. Watch `kubectl -n backstage logs deploy/backstage`. A page that stops
   working is a refused permission: add a rule for it (default is DENY).

### PRs as the signed-in user (designed, off)

Today every PR is authored by the `backstack` App, so GitHub's "the author
cannot approve" rule never fires. With the user as author, it does.

- Templates: add a `RepoUrlPicker` field with
  `requestUserCredentials.secretsKey: USER_OAUTH_TOKEN`, and pass
  `token: ${{ secrets.USER_OAUTH_TOKEN }}` to `publish:github:pull-request`.
  Both exist in Backstage 1.57. The app needs no change (default `ScmAuth`).
- The login GitHub App: add Contents and Pull requests read and write, and
  install it on `platform-gitops`. The user needs write access to the repo.
- `backstack` stays, for reading files and runs with no user.

Unverified, test first: that the login App's user token can create the branch
and PR; token refresh if "Expire user authorization tokens" is on; branch
creation limits in the ruleset; the edit form shows one extra field (only for
the token).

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
