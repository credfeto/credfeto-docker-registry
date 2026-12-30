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
`registry-cache-data` volume (`/data/cache`); `update` hands the folder's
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
| `WATCHTOWER_SCHEDULE`       | `0 18 * * * *` | When watchtower applies updates   |
| `REGISTRY_FIREWALL_ENFORCE` | unset          | `true` enforces the host firewall |

`WATCHTOWER_SCHEDULE` is a 6-field cron expression with seconds first:
`second minute hour day month weekday`. The default runs hourly at 18 minutes
past the hour. Set a different value in `.env` to update hosts at different
times, for example:

```sh
WATCHTOWER_SCHEDULE="0 48 * * * *"
```

Watchtower removes superseded images after each update (`WATCHTOWER_CLEANUP`).

## Host firewall

`update` runs `firewall/configure`, which locks the docker cache down for ingress and egress, the same way as the DNS, monitoring and key servers:

| Filter                               | Traffic                     | Allowed                                                                                                                                                                                     |
|--------------------------------------|-----------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `reg_ingress` (nftables)             | LAN -> published port       | the cache (tcp 8081) from the reverse proxies only, since every host reaches it as `docker-cache.markridgwell.com` through Traefik                                                          |
| `host_out` (nftables `reg_egress`)   | host -> anywhere            | DNS to the fleet's DNS servers, NTP to the router, HTTPS to the proxies, journald uploads to monitoring, GitHub, ghcr.io, Docker Hub, Cloudflare, chaotic-aur, pkgstats, the Arch WKD, ICMP |
| `docker_fwd` (nftables `reg_egress`) | containers -> outside world | DNS, HTTPS to the proxies, Docker Hub and Cloudflare (the cache's upstream and Watchtower), ghcr.io (Watchtower checks the zot image)                                                       |

SSH to the host is left to the host's base configuration. The zone rules `update` adds for ports 8008, 8080 and 8081 do not filter the published container port (Docker translates it before firewalld's rules run); the host firewall does.

Ingress is an nftables table of its own (`firewall/ingress.nft.template`, loaded by `registry-ingress-firewall.service` before Docker starts) because firewalld accepts Docker's translated traffic before its policies run. Egress is a table of its own too: the whole table, address sets included, is replaced in a single `nft -f` transaction, so a refresh never makes firewalld reload, and a ruleset that fails to load leaves the previous one in place.

Two timers keep it current:

* `registry-egress-refresh.timer` (30 seconds after boot, then every 10 minutes) rebuilds the table's address sets for destinations without a stable address: names resolved from DNS (a name that does not resolve keeps its last good addresses), plus GitHub's and Cloudflare's published ranges (`firewall/github-egress-ranges` and `firewall/cloudflare-egress-ranges`). It only loads the table when it differs from the loaded one.
* `registry-firewall-sync.timer` (every 15 minutes) pulls the checkout and re-runs `firewall/configure` when anything under `firewall/` changed since the commit it last applied. Container changes still wait for `update`.

The `Repo: Update egress ranges` workflow regenerates the two range files daily and commits any change to main, refusing a list that has shrunk by more than a fifth.

`REGISTRY_FIREWALL_ENFORCE` in `.env` is the only switch. Unset or anything other than `true` is observation mode: every rule is in place, but traffic that matches none of them still flows and is logged with the prefix `reg-ingress-unmatched:`, `reg-egress-unmatched:` or `reg-egress-docker-unmatched:` (rate-limited to 30 a minute). Run in observation mode first and check the journal for anything legitimate that is not covered:

```sh
sudo journalctl -k --since -1d | grep -E 'reg-[a-z-]+-unmatched'
```

then set `REGISTRY_FIREWALL_ENFORCE=true` and run `./update`. Every host pulls images through this cache, so check `curl -fsS https://docker-cache.markridgwell.com/v2/` from another host straight after enforcing. To see the live egress rules:

```sh
sudo nft list table inet reg_egress
```
