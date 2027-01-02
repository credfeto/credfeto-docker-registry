# credfeto-docker-registry

Docker Registry

## Docker Hub cache

The `cache` service is [zot](https://zotregistry.dev) acting as a pull-through
cache for Docker Hub, published on port 8081 (`docker-cache.markridgwell.com`
through Traefik). Hosts list it in Docker's `registry-mirrors`. Its config is
`zot-config.json`:

* **On-demand sync** from `https://registry-1.docker.io`: the first pull of an
  image copies its manifest, blobs and OCI referrers (attestations, signatures)
  into local storage, so `GET /v2/<repo>/referrers/<digest>` is answered from the
  cache and clients never fall back to Docker Hub. Docker Hub is never polled.
* **Docker media types**: `http.compat: ["docker2s2"]` lets it store the Docker
  schema 2 manifests Docker Hub serves.
* **Tag re-checks**: a cached tag is checked against Docker Hub at most once an
  hour (`manifestCheckInterval`), and a check that takes longer than 10 seconds
  (`manifestCheckTimeout`) serves the cached copy instead of failing the pull.
* **Clean-up**: zot's own garbage collection and retention replace the old
  `cache-gc` job. Images, tagged or not, that have not been pulled for 30 days
  are removed, then their unreferenced blobs.
* **Access**: anonymous read only; nothing can be pushed to it.

zot runs as the image's nonroot user (uid 65532) and keeps the existing
`registry-cache-data` volume (`/data/cache`); `install` hands the folder's
contents to that user. zot stores each repository in its own folder there,
next to the old `registry` data in `/data/cache/docker/registry`, which it
can't read as images: the first pull of each image after the switch is a cold
fill from Docker Hub. Once the new cache is serving, remove the old data by
hand with `sudo rm -rf /data/cache/docker/registry` (not all of
`/data/cache/docker`: zot keeps Docker Hub's `docker/*` images there too).

## Configuration

Copy `.env.example` to `.env` and set the values for the host. Docker Compose
reads `.env` from the project directory.

| Variable                    | Default        | Purpose                           |
|-----------------------------|----------------|-----------------------------------|
| `UPDATE_MINUTE`             | `18`           | Minute past each hour to update   |
| `REGISTRY_FIREWALL_ENFORCE` | unset          | `true` enforces the host firewall |

See [Scheduled updates](#scheduled-updates) for `UPDATE_MINUTE`.

## Host scripts

The checkout has the same four scripts at its top as every git-deployed stack:

| Script      | Does                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
|-------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `install`   | Sets up everything that runs on the host: the data folders (`/data/registry`, `/data/cache`, the cache owned by the zot user) and the volumes bound to them, the firewalld zone rules for ports 8008, 8080 and 8081, the units and timers in `systemd/` (`registry-update.timer`, `registry-firewall-sync.timer`, `registry-egress-refresh.timer` and the boot service `registry-ingress-firewall.service`) and the `/usr/local/sbin/registry-update` and `registry-firewall-sync` links. Then calls `update`. Idempotent: safe to re-run. |
| `update`    | What the hourly timer runs. Brings in committed changes: `git pull --ff-only` (under the update lock), images, `docker compose up -d`, and, when there is a commit it has not applied yet, the host firewall (`firewall/configure`). It does not set up services, except that it runs `install --no-update` when the commits it applies changed the units.                                                                                                                                                                                 |
| `uninstall` | Tears down everything `install` set up: stops and removes the stack, disables and removes the units and timers (which removes the ingress table), deletes the egress table `inet reg_egress`, removes the zone rules, the links, `registry-egress`, `/etc/credfeto-docker-registry`, `/usr/local/share/credfeto-docker-registry` and the state in `/var/lib/credfeto-docker-registry`. Leaves the volumes, `/data/registry`, `/data/cache` and `.env` alone unless run with `--purge`.                                                     |
| `reset`     | Calls `uninstall`, then `install`, so it ends in the same state as a fresh `install`.                                                                                                                                                                                                                                                                                                                                                                                                                                                      |

* `install` is the way to re-apply the host set-up by hand; a manual `./update` no longer does it. Run `./install` after changing `UPDATE_MINUTE` or `REGISTRY_FIREWALL_ENFORCE` in `.env`. `install --no-update` sets up the host and stops there; the firewall tables then wait for the next `update`.
* A manual `./update` with no new commit no longer repairs drift: it no longer re-adds the zone rules, re-owns `/data/cache` or runs `firewall/configure`, so a rule removed by hand, for example, stays removed. Only `./install`, or the next commit `update` applies (for the firewall tables), puts it back.
* `uninstall` deletes the egress table `inet reg_egress` and the ingress table `inet reg_ingress`, so the host's traffic is unfiltered until the next `./install`.
* `uninstall` and `reset` stop the cache, so every host's image pulls fall back to Docker Hub (or fail, where the mirror is required) until it is back.
* `update` records the commit it applied in `/var/lib/credfeto-docker-registry/update-applied-head` (root-owned) at the end of a successful run only, so a failed run is applied again by the next one. It compares `HEAD` with that record, not only with its own pull, so a commit `registry-firewall-sync` pulled first is still applied.
* When a commit between the record and `HEAD` changes `systemd/`, `install` or `lib/units.sh` (what `install` renders into the units and timers), `update` runs `install --no-update` first, so a changed unit or timer lands without a manual run. A host with no record gets the same. A run with nothing new touches no units.
* Shared code is in `lib/`, one small file per concern, and each script sources only what it uses: `log.sh` (`die`, `info`, `warn`, `success`), `root.sh` (`as_root`), `env.sh` (reading `.env`), `lock.sh` (the update lock), `git.sh` (git as the checkout's owner), `state.sh` (state, program and data paths), `units.sh` (the units and the timer minute) and `firewall.sh` (the zone rules). `firewall/configure` and `firewall/sync` use them too.

## Scheduled updates

`install` installs and enables `registry-update.timer`, which runs `update` as root through `registry-update.service` once an hour, at a fixed minute with no random delay. Nothing else updates the containers.

Each run:

1. Refreshes the egress table, pulls the checkout (`git pull --ff-only`) and, when that brought new commits, re-runs the new `update` once.
2. When the commits since the last applied one changed the units (see [Host scripts](#host-scripts)), runs `install --no-update`.
3. Pulls the images (`docker compose pull`) and runs `docker compose up -d --remove-orphans`, which recreates only the containers whose image or config changed, then removes dangling images (`docker image prune -f`). A run with nothing new recreates nothing.
4. When the checkout is at a commit `update` has not applied yet (whoever pulled it, this run or `registry-firewall-sync.timer`), runs `firewall/configure` and records the commit. A run with nothing new, by hand or by the timer, skips this.
5. Exits non-zero on any failure, so a failed run shows in `systemctl --failed`.

`install`, `update`, `uninstall`, the timer and `registry-firewall-sync` all hold `/run/registry-update.lock`, so no two of them pull the checkout or change the host at once: a manual run while another holds the lock stops with an error, a timer run waits up to 2 minutes for it and is then skipped (exit 75, counted as success), and a firewall sync that finds it held skips that run. As root, `update` and the firewall sync run git as the checkout's owner, so the scheduled pulls leave no root-owned files in the checkout.

When `UPDATE_MINUTE` is unset, the minute comes from the minute field of an old `WATCHTOWER_SCHEDULE` still in `.env` (`0 48 * * * *` gives minute `48`), so a host keeps its old Watchtower minute without an `.env` edit; with neither set, the timer runs at minute `18`. A schedule whose minute is not a single number stops `install` and `update` before they change anything: set `UPDATE_MINUTE` instead. After changing `UPDATE_MINUTE`, run `./install` to apply it.

To update by hand and check the timer:

```sh
./update
systemctl list-timers registry-update.timer
journalctl -u registry-update.service --since -1d
```

## Host firewall

`update` runs `firewall/configure` when it applies a commit (and so does `install`, which ends by running `update`). It locks the docker cache down for ingress and egress, the same way as the DNS, monitoring and key servers. It installs the program and files the firewall units run and read and reloads the tables; the units themselves are in `systemd/` and set up by `install`:

| Filter                               | Traffic                     | Allowed                                                                                                                                                                                     |
|--------------------------------------|-----------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `reg_ingress` (nftables)             | LAN -> published port       | the cache (tcp 8081) from the reverse proxies only, since every host reaches it as `docker-cache.markridgwell.com` through Traefik                                                          |
| `host_out` (nftables `reg_egress`)   | host -> anywhere            | DNS to the fleet's DNS servers, NTP to the router, HTTPS to the proxies, journald uploads to monitoring, GitHub, ghcr.io, Docker Hub, Cloudflare, chaotic-aur, pkgstats, the Arch WKD, ICMP |
| `docker_fwd` (nftables `reg_egress`) | containers -> outside world | DNS, HTTPS to the proxies, Docker Hub and Cloudflare (the cache's upstream)                                                                                                                 |

SSH to the host is left to the host's base configuration. The zone rules `install` adds for ports 8008, 8080 and 8081 (`lib/firewall.sh`) do not filter the published container port (Docker translates it before firewalld's rules run); the host firewall does.

Ingress is an nftables table of its own (`firewall/ingress.nft.template`, loaded by `registry-ingress-firewall.service` before Docker starts) because firewalld accepts Docker's translated traffic before its policies run. Egress is a table of its own too: the whole table, address sets included, is replaced in a single `nft -f` transaction, so a refresh never makes firewalld reload, and a ruleset that fails to load leaves the previous one in place.

Two timers keep it current:

* `registry-egress-refresh.timer` (30 seconds after boot, then every 10 minutes) rebuilds the table's address sets for destinations without a stable address: names resolved from DNS (a name that does not resolve keeps its last good addresses), plus GitHub's and Cloudflare's published ranges (`firewall/github-egress-ranges` and `firewall/cloudflare-egress-ranges`). It only loads the table when it differs from the loaded one.
* `registry-firewall-sync.timer` (every 15 minutes) pulls the checkout and re-runs `firewall/configure` when anything under `firewall/` changed since the commit it last applied. It holds the update lock while it runs and skips when `update` is running, and pulls as the checkout's owner. Container changes, and changes to the units in `systemd/`, are applied by `registry-update.timer` (see [Scheduled updates](#scheduled-updates)).

The `Repo: Update egress ranges` workflow regenerates the two range files daily and commits any change to main, refusing a list that has shrunk by more than a fifth.

`REGISTRY_FIREWALL_ENFORCE` in `.env` is the only switch. Unset or anything other than `true` is observation mode: every rule is in place, but traffic that matches none of them still flows and is logged with the prefix `reg-ingress-unmatched:`, `reg-egress-unmatched:` or `reg-egress-docker-unmatched:` (rate-limited to 30 a minute). Run in observation mode first and check the journal for anything legitimate that is not covered:

```sh
sudo journalctl -k --since -1d | grep -E 'reg-[a-z-]+-unmatched'
```

then set `REGISTRY_FIREWALL_ENFORCE=true` and run `./install`. Every host pulls images through this cache, so check `curl -fsS https://docker-cache.markridgwell.com/v2/` from another host straight after enforcing. To see the live egress rules:

```sh
sudo nft list table inet reg_egress
```

## Tests

```sh
./acceptance-test
```

`./acceptance-test` runs every bats test in `test/` (with `--jobs` when GNU parallel is installed) and exits non-zero if any fails. It needs `bats`.

The tests run the real `install`, `update`, `uninstall`, `reset`, `firewall/configure` and `firewall/sync` on a throwaway host: a local origin and checkout, every host path under a temporary root (`REGISTRY_UPDATE_ROOT`, unset on a real host) and stubs on `PATH` for `sudo`, `systemctl`, `docker`, `firewall-cmd`, `nft` and the rest (`test/helpers/`). No root is needed. `test/first-deploy.bats` starts from a host set up by the versions before the host scripts, as the existing timer finds it. The `PR: Acceptance Tests` workflow runs `./acceptance-test` on every pull request.
