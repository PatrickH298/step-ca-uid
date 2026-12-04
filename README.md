# step-ca-uid

[smallstep's step-ca image](https://hub.docker.com/r/smallstep/step-ca) with
one change: its binary carries no file capability, so step-ca runs as a uid of
your choosing with every capability dropped.

## Why

Upstream gives `/usr/local/bin/step-ca` the file capability
`cap_net_bind_service`, so that it can listen on ports below 1024 without
root. The kernel refuses to run a binary whose file capabilities the process
cannot have. In a container with every capability dropped
(`cap_drop: [ALL]`), upstream's image stops at:

```
exec /usr/local/bin/step-ca: operation not permitted
```

The [`Dockerfile`](Dockerfile) replaces the binary with a copy of itself,
which carries no capability. Everything else is upstream's: the entrypoint and
its `DOCKER_STEPCA_INIT_*` settings, the command, the health check, the `step`
user and `/home/step`.

The one consequence: step-ca cannot listen on a port below 1024. Upstream's
default, 9000, is fine; publish or proxy it to another port if you need to.

## Image

Published to GitHub Container Registry for `linux/amd64` and `linux/arm64`.
Tags follow the step-ca version:

| Tag | Tracks |
| --- | --- |
| `0.30.2` | step-ca 0.30.2 |
| `0.30` | the newest `0.30.x` |
| `latest` | the newest version |

Every tag is rebuilt weekly and on every change to `main`, so a tag can point
at a new image. Pin the digest as well, and let Renovate propose updates:
`ghcr.io/patrickh298/step-ca-uid:0.30.2@sha256:…`.

## Running it

```yaml
services:
  step-ca:
    image: ghcr.io/patrickh298/step-ca-uid:0.30.2@sha256:…
    restart: unless-stopped
    # A uid and gid of its own: they own the CA's private keys.
    user: "24300:24300"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    environment:
      # First start only: creates the CA (upstream's entrypoint).
      DOCKER_STEPCA_INIT_NAME: Example CA
      # localhost first: the health check calls the CA at the first name,
      # from inside the container, where the others may not resolve.
      DOCKER_STEPCA_INIT_DNS_NAMES: localhost,ca.example.com
    ports:
      - "9000:9000"
    volumes:
      - type: volume
        source: step
        target: /home/step
        volume:
          nocopy: true
    healthcheck:
      # Upstream's own check, probed every second until it first passes:
      # without start_interval, `docker compose up --wait` waits 30 s.
      start_period: 60s
      start_interval: 1s

volumes:
  step:
```

- **The uid must own `/home/step`**: a bind mount owned by it, or a named
  volume given to it once, for example:

  ```bash
  docker run --rm --user 0:0 --cap-drop ALL --cap-add CHOWN --mount type=volume,src=myproject_step,dst=/home/step,volume-nocopy=true --entrypoint chown ghcr.io/patrickh298/step-ca-uid:0.30.2 24300:24300 /home/step
  ```

- **A named volume needs `nocopy`.** The image's `/home/step` is empty and
  owned by uid 1000, and Docker copies it, owner included, into an empty
  volume on every start until the CA writes to it.
- **The first start** creates the CA, prints the generated administrator
  password once in the log, and keeps the CA's password in
  `/home/step/secrets/password`. Later starts use the existing CA. Upstream's
  documentation covers the `DOCKER_STEPCA_INIT_*` settings.
- step-ca stops within a second of `docker stop`, with exit code 0.

## Updates

Renovate ([`renovate.json`](renovate.json)) proposes each new step-ca version
as a pull request that changes the `FROM` line. CI builds and tests both
platforms; merging publishes the image under the new version's tags. Nothing
merges itself: read step-ca's release notes first, as a CA is long-lived
state.

Renovate pushes its branches with git, not through GitHub's API
(`platformCommit: disabled`). This repository's commit IDs are SHA-256.
Renovate's API path reads them with a pattern made for 40-character IDs, finds
no changed file, and creates no branch: every update would stay under *Other
Branches* on the dependency dashboard and never become a pull request.
Renovate's own commits lose GitHub's *Verified* mark; the squash merge onto
`main` is still signed by GitHub. Remove the setting once Renovate reads
SHA-256 IDs there.

The weekly rebuild republishes the current tags from whatever upstream holds
under its tag, so an image upstream rebuilds under the same version arrives
too.

## CI

Every pull request runs [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

- **Lint**: yamllint, shellcheck, actionlint and zizmor, at the versions and
  hashes pinned in [`ci/requirements.txt`](ci/requirements.txt).
- **Build (amd64)** and **Build (arm64)**, each on a runner of its own
  architecture (the Dockerfile's `RUN` step would otherwise need emulation):
  the image, then [`ci/smoke-test.sh`](ci/smoke-test.sh), which runs it as an
  unprivileged uid with every capability dropped and a read-only root
  filesystem. It checks that step-ca starts, that a new CA becomes healthy
  and answers `/health`, a clean stop, and a second start from the existing
  CA. Upstream's image runs as a control: if it ever starts without
  capabilities, CI warns that this image may no longer be needed.
- **Image**: passes once both platforms pass. From `main` it joins them into
  one multi-platform image and publishes it under the tags.

The workflow uses no third-party actions: only GitHub's checkout action,
pinned to a commit, and the runner's docker CLI.

[`.github/rulesets/main.json`](.github/rulesets/main.json) protects `main`:
changes arrive through pull requests, squash-merged, as signed commits, once
**Lint** and **Image** pass on a branch that is up to date with `main`.
[`.github/rulesets/release-tags.json`](.github/rulesets/release-tags.json)
keeps `v*` tags to administrators; CI creates none.
