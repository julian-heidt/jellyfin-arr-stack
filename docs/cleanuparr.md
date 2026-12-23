# Cleanuparr

Cleanuparr watches the Sonarr and Radarr queues and the qBittorrent torrents behind them, and removes downloads that go wrong. Cleanuparr is optional. You configure it in its own web UI.

## What the compose file runs

- Image `ghcr.io/cleanuparr/cleanuparr:2.11.5`. The tag has no `v` prefix, and the `v2.11.5` tag does not exist on GHCR. The file pins the version instead of using `latest`.
- The web UI on port 11011, published on all host interfaces.
- `PUID=1000`, `PGID=1000` and `UMASK=022` in its `environment` block. The Cleanuparr installation documentation uses the same variables, and the image has no default user, so it starts as root. The file sets no `user:` line.
- `TZ` from `stack.env` through compose interpolation, which is why every compose command passes `--env-file stack.env`. Without the flag it falls back to `Etc/UTC`.
- No `env_file`. Cleanuparr never receives the VPN credentials or the API keys from `stack.env`. You enter the app keys in its web UI.
- The volume `cleanuparr_config` at `/config`. It holds a SQLite database, so by default it is an NFS volume at `${APPDB_EXPORT}/cleanuparr/config`. See [lessons.md](lessons.md) for the reason.
- A health check, `curl -f http://localhost:11011/health`. The image ships `curl`.

## What it can do

The [Cleanuparr features page](https://github.com/Cleanuparr/Cleanuparr/blob/v2.11.5/docs/docs/2_features.mdx) for this version lists these features.

- A strike system that marks bad downloads and removes and blocks them after a maximum number of strikes.
- Removal of downloads that fail to import, stall, sit in the metadata state, download slowly or have a long estimated completion time.
- A malware blocker that blocks or removes downloads whose files match a blocklist.
- A new search for each item it removes from the arrs.
- Searches for missing items and for quality upgrades, cleanup of downloads that have seeded long enough, and detection of orphaned downloads and orphaned files.

The compose file mounts no downloads folder into the container. The Cleanuparr documentation says the orphaned files scanner needs the configured directories mounted into the container, and that the hardlink check for seeding cleanup needs the downloads directory mounted the same way as for the download client. Leave those features off. The queue cleaner and the malware blocker work through the arr and qBittorrent APIs.

The features page describes removals as remove and block. Check the Blocklist page under Activity in Sonarr or Radarr after the first real removal to see what Cleanuparr did. The malware blocker documentation says that with its private torrent option on, private torrents that match the blocklist are deleted from the download client, and it says to use that option with extreme caution. Read the project documentation before you enable any private torrent option.

## Create the config directory

With the NFS volume, create the directory on the NAS below the export that `APPDB_EXPORT` names, and own it by user 1000. Compose does not create it.

```bash
sudo mkdir -p /mnt/appdata/appdb/cleanuparr/config
sudo chown 1000:1000 /mnt/appdata/appdb/cleanuparr/config
sudo chmod 775 /mnt/appdata/appdb/cleanuparr/config
```

With `media-stack-no-nfs.override.yml`, the volume is a bind mount at `${APPDATA_DIR}/cleanuparr/config`. Create it on the Docker host as [install.md](install.md) shows.

## Start it

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml up -d cleanuparr
```

Add `-f media-stack-no-nfs.override.yml` if you use it. Then check the health status:

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml ps cleanuparr
```

## First run

1. Open `http://your-server-ip:11011` right after the first start and set up the account when it asks.
2. Add the download client. Choose qBittorrent and set the host to `http://gluetun:8080`. qBittorrent shares gluetun's network, so this is the address that Sonarr and Radarr use too. The download client settings take a user name and password. Enter your qBittorrent credentials.
3. Add Sonarr at `http://sonarr:8989` and Radarr at `http://radarr:7878`. Paste each API key from the app under Settings, General, Security. The keys go only into Cleanuparr's own settings. Set the API version setting to the version that matches your install. The Cleanuparr documentation lists the version to use for each app.
4. In the General settings, turn on the dry run setting. The documentation says it logs all operations without making changes. Read the log, then turn it off.
5. In the General settings, leave the setting that disables authentication for local addresses off. The documentation says that when it is on, users on the local network can use Cleanuparr without logging in.
6. Enable the queue cleaner and the malware blocker after the clients are configured, and choose your rules and blocklists.

The setting names in the web UI differ slightly from the names in the documentation, so look for the dry run and local address authentication settings by meaning.

If you load a blocklist from a URL, Cleanuparr needs outbound internet access.

Cleanuparr has no memory limit in the compose file. Check `docker stats cleanuparr` now and then.
