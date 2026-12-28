# Operations

Every command below uses `--env-file stack.env -f media-stack-gluetun.yml`. Add `-f media-stack-no-nfs.override.yml` if you use the override, and pass the same files every time. Set a shell variable to shorten the commands:

```bash
dcm() { docker compose --env-file stack.env -f media-stack-gluetun.yml "$@"; }
```

Add the override file inside the function if you use it. The examples below use `dcm`.

## Daily commands

```bash
dcm ps                       # state and health of every service
dcm logs -f sonarr           # follow one service's log
dcm restart sonarr           # restart one service
dcm up -d                    # start or update everything
dcm stop                     # stop everything, keep the containers
dcm down                     # remove the containers, keep the data
docker stats                # CPU and memory per container
```

The compose file sets no CPU or memory limit on any service, so check `docker stats` when the host is slow.

Compose names the project after the directory, so the volumes read `jellyfin-arr-stack_<name>`. All but `gluetun_data` are bind-style or NFS volumes, so their data sits under `APPDATA_DIR` or on the NFS share, and removing one with `docker volume rm` does not delete that data. `gluetun_data` is a plain named volume for gluetun's `/gluetun` directory, so removing it deletes its contents, and the backup below does not include it.

## Image versions

Fourteen images pin a version. Only gluetun uses the `latest` tag.

| Pinned image | Tag |
| --- | --- |
| `lscr.io/linuxserver/qbittorrent` | `5.3.1_v2.1.3-ls491` |
| `lscr.io/linuxserver/prowlarr` | `3.1.0.5799-ls170` |
| `ghcr.io/flaresolverr/flaresolverr` | `v3.5.2` |
| `lscr.io/linuxserver/radarr` | `7.0.3.10918-ls328` |
| `lscr.io/linuxserver/sonarr` | `4.0.20.3014-ls7` |
| `ghcr.io/seerr-team/seerr` | `v3.5.2` |
| `jellyfin/jellyfin` | `12.4` |
| `lscr.io/linuxserver/bazarr` | `1.6.3` |
| `ghcr.io/recyclarr/recyclarr` | `9.2.0` |
| `ghcr.io/haveagitgat/tdarr` | `3.14.00` |
| `ghcr.io/cleanuparr/cleanuparr` | `2.11.5` |
| `ghcr.io/onedr0p/exportarr` | `v2.3.0` |
| `ghcr.io/martabal/qbittorrent-exporter` | `v2.0.4` |
| `jc21/nginx-proxy-manager` | `2.17.1` |

A `pull` can change what runs for gluetun. The compose file keeps it on `latest` on purpose. The [gluetun wiki](https://github.com/qdm12/gluetun-wiki/blob/main/setup/docker-image-tags.md) says `latest` points at the last commit of the master branch, which is the edge of development, and that `v3` gives the latest stable release. The maintainer asks users to run `latest` so that issues surface sooner. Pin `v3` if you prefer the stable line.

Run `bash scripts/validate.sh` to list the images on `latest` at any time.

## Update a service

1. Read the release notes of the new version.
2. For a pinned image, change the tag on its `image:` line.
3. For gluetun, record what runs now, so you can go back. This prints the image digest:

   ```bash
   docker image inspect --format '{{index .RepoDigests 0}}' qmcgaw/gluetun:latest
   ```

4. Pull and recreate only that service:

   ```bash
   dcm pull sonarr
   dcm up -d sonarr
   ```

5. Check `dcm ps` and the log of the service.

Compose recreates a service when its configuration changes, including a `stack.env` value that the service receives. A whole-stack `dcm up -d` after you edit `stack.env` therefore recreates each service that receives a changed variable. A change to `TZ`, `PUID` or `PGID` includes gluetun. Name the service if you want to recreate only that one.

Update Nginx Proxy Manager as [nginx-proxy-manager.md](nginx-proxy-manager.md) describes.

### Jellyfin major versions

The `jellyfin` image is pinned to `12.4`. The [Jellyfin 12.0 release notes](https://github.com/jellyfin/jellyfin/releases/tag/v12.0) say that release includes database changes that prevent rolling back without a full restore. Back up `jellyfin/config` before you move to a new major version, and read the Jellyfin release notes first.

### Sonarr, Radarr and Prowlarr moved to NFS

Their volumes used to be bind mounts under `APPDATA_DIR`. An existing install keeps the old volumes until you remove them, and new NFS directories start empty. Before you recreate these three apps, choose one. Without a NAS, use `media-stack-no-nfs.override.yml`. With a NAS, stop the three apps and their exporters, copy each config directory to the NAS, then remove those six containers and the three old volumes. To keep only these three apps local, write your own override for `sonarr_config`, `radarr_config` and `prowlarr_config`, because the shipped one moves Tdarr and Cleanuparr off NFS too.

## Roll back

For a pinned image, put the previous tag back on the `image:` line and run `dcm up -d <service>`.

For gluetun, pin the digest you recorded before the update. Edit the `image:` line to `qmcgaw/gluetun@sha256:<digest>` and run `dcm up -d gluetun`. Change it back to `latest` once the fix is out.

A rollback restores the program and not its data. If the new version migrated its database, restore the backup of that service's config directory as well.

## Back up

Stop the services so the SQLite databases are consistent, then archive the application data without the media and the caches:

```bash
dcm stop
sudo tar -czf "stack-config-$(date +%Y%m%d).tar.gz" -C "$APPDATA_DIR" \
  --exclude=./media --exclude=./jellyfin/cache --exclude=./tdarr/cache .
dcm start
```

The archive includes `recyclarr/recyclarr_password.txt`. Store it somewhere private. Copy `stack.env` separately, because it lives in the repository directory and holds your credentials.

If you use the NFS volumes, the Sonarr, Radarr, Prowlarr, Tdarr and Cleanuparr data is on the NAS, not under `APPDATA_DIR`. Back up the appdb share there. With the non-NFS override, they are under `APPDATA_DIR` and the archive already contains them.

Check that the archive lists the files you expect:

```bash
tar -tzf stack-config-YYYYMMDD.tar.gz | head
```

## Restore

```bash
dcm down
sudo tar -xzf stack-config-YYYYMMDD.tar.gz -C "$APPDATA_DIR"
dcm up -d
```

## Check the VPN

```bash
docker exec qbittorrent curl -s https://ifconfig.me/ip
```

The address must differ from your home address. [security.md](security.md) also describes what happens when gluetun stops.

## Clean up

Remove images that no running container uses after an update:

```bash
docker image prune
```
