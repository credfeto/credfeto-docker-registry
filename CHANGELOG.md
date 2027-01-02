# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

<!--
Please ADD ALL Changes to the UNRELEASED SECTION and not a specific release
-->

## [Unreleased]
### Security
- Firewall: the reverse proxies' Servers VLAN addresses are no longer allowed, only their DMZ ones
- Firewall: the reverse proxies' DMZ VLAN addresses are allowed alongside their Servers VLAN ones
- Host ingress/egress firewall (`firewall/configure`), observe-only until REGISTRY_FIREWALL_ENFORCE
### Added
- Example environment file (.env.example) and a README Configuration section documenting settings
- install, update, uninstall and reset per the host script contract, shared code in lib/ - #35
### Fixed
- Firewall: allow Docker Hub's CloudFront CDN (`production.cloudfront.docker.com`) for cold fills
- Firewall: egress runs take a lock and use a unique temp file so concurrent runs no longer fail
- Firewall: resolved CDN-fronted destinations stay allowed for 7 days after last seen
- `./update` re-runs itself after `git pull`, so update script changes take effect on the same run
- Invalid ':r' volume mode in docker-compose.yml corrected to ':ro' so volumes mount read-only
- Registry cache healthcheck runs every 60 s instead of 5 s, cutting disk reads of the zot binary
### Changed
- Watchtower now removes old images after updating containers (WATCHTOWER_CLEANUP=true)
- Watchtower schedule is configurable with WATCHTOWER_SCHEDULE instead of WATCHTOWER_POLL_INTERVAL
- Host egress firewall is one atomic nftables table (`inet reg_egress`), not firewalld policies
- Update egress ranges workflow uses the shared commit action instead of git-auto-commit-action
- Docker Hub cache is zot with on-demand sync, so referrers and attestations are served locally
- Replaced Watchtower with registry-update.timer, an hourly ./update at UPDATE_MINUTE (#31)
### Deprecated
### Removed
### Deployment Changes

<!--
Releases that have at least been deployed to staging, BUT NOT necessarily released to live.  Changes should be moved from [Unreleased] into here as they are merged into the appropriate release branch
-->

## [0.0.0] - Project created