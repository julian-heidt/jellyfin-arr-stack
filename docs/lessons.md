# Lessons

This page covers the parts of the stack that are easy to get wrong. Each section says what the compose file does, gives the upstream source for the claim, and shows how to check it on your own host.

## Jellyfin and "database is locked"

Jellyfin keeps its SQLite database in its data directory. In the container image that directory is `/config`, which the compose file maps to `${APPDATA_DIR}/jellyfin/config`. SQLite reports `SQLITE_BUSY` as error code 5, which is the `SQLite Error 5: 'database is locked'` message in the Jellyfin log.

Jellyfin has a setting for this. Its troubleshooting page, under "Database Locked Errors", tells you to look for `Database Locked` in the log when scans fail or data looks inconsistent. The page describes three values of `LockingBehavior` in `database.xml`. It does not name network shares as a cause. SQLite's own page on [use over a network](https://www.sqlite.org/useovernet.html) says that opening a database file on a network filesystem is usually not the best way to share a SQLite database, and that network filesystems add failure modes.

| Value | Behavior |
| --- | --- |
| `NoLock` | The default, which the page says should work for most users. |
| `Optimistic` | Jellyfin attempts every write and retries it when it fails. |
| `Pessimistic` | Jellyfin blocks all reads while any write runs. The page says it has a significant performance impact and recommends it only when `Optimistic` does not help. |

The compose file sets `Optimistic`. It defines the file as an inline config, `jellyfin_database_xml`, and mounts it into the container at `/config/config/database.xml`. The Jellyfin container image sets `JELLYFIN_CONFIG_DIR` to `/config/config`, and the Jellyfin configuration page says `database.xml` belongs in the configuration directory. The Jellyfin page tells you to stop the server, edit `database.xml` and start the server again. Inline `content` needs Docker Compose 2.23.1 or later. Compose 2.23.0 rejects the key with `Additional property content is not allowed`, and 2.23.1 accepts it.

Check that it applied:

```bash
docker exec jellyfin cat /config/config/database.xml
```

The output must contain `<LockingBehavior>Optimistic</LockingBehavior>`. To measure the problem itself, count the log lines that contain `database is locked`.

If locks continue, the Jellyfin documentation tells you to lower the parallel library scan task limit in the admin dashboard before you change the locking mode, and to set it to half your cores if it is 0.

To undo it, remove the `configs` entries from the `jellyfin` service and the top-level `jellyfin_database_xml` config, then recreate the service. If a `database.xml` file is left in `${APPDATA_DIR}/jellyfin/config/config/` afterwards, stop Jellyfin and set `<LockingBehavior>NoLock</LockingBehavior>` in it, or delete the file. The Jellyfin configuration page says the file is optional and that Jellyfin uses its built-in defaults when it is missing.

## SQLite on NFS

Sonarr, Radarr, Prowlarr, Tdarr and Cleanuparr keep SQLite databases. The Tdarr documentation says Tdarr stores credentials in its SQLite database, and the Cleanuparr source has a SQLite persistence project. The compose file puts them on dedicated NFS volumes, `sonarr_config`, `radarr_config`, `prowlarr_config`, `tdarr_server`, `tdarr_configs`, `tdarr_logs` and `cleanuparr_config`, below the path in `APPDB_EXPORT`, apart from the rest of the application data.

SQLite flushes data to mass storage while it commits a transaction, as its [atomic commit](https://www.sqlite.org/atomiccommit.html) page describes. On a network filesystem the flush has to reach the server, and an application that commits often can stall while it waits.

Measure it on the mount you care about. This writes 500 blocks of 4 KiB and waits for each one to reach stable storage. Divide the elapsed time by 500 to get the cost of one sync write:

```bash
dd if=/dev/zero of="$APPDATA_DIR/ddtest" bs=4k count=500 oflag=dsync
rm "$APPDATA_DIR/ddtest"
```

Run the same command on a local disk to compare.

There are three ways out.

1. Put the database on local disk. `media-stack-no-nfs.override.yml` does this for the seven volumes.
2. On a ZFS NAS, put the database share on its own dataset and set `sync=disabled` on that dataset. The OpenZFS documentation says this disables synchronous requests and commits file system transactions to stable storage only periodically.
3. Give the pool a separate log device. The OpenZFS documentation says separate intent log devices can give better performance for synchronous writes.

Option 2 has a cost. The OpenZFS documentation calls it very dangerous for databases and NFS and says to use it only when you understand the risks. After a crash or power loss, the most recent writes can be missing. SQLite's page [how to corrupt an SQLite database file](https://www.sqlite.org/howtocorrupt.html) lists failure to sync as a cause of corruption. Set the option on the database dataset only, never on a dataset that holds data you cannot recreate, and back the databases up.

If `APPDATA_DIR` is itself a network mount, the same guidance applies to every service that keeps a SQLite database under it. Jellyfin does.

## Compose variables and env_file

A service's `env_file` puts every line of the file into that container, so one shared file hands each service every secret in it. It also does not feed `${VAR}` expressions elsewhere in the compose file. The compose file therefore uses no `env_file`. Each service lists names under `environment:`, such as `- OPENVPN_USER`, and compose takes the value from the shell or `--env-file`, or leaves the name out when neither sets it. That is why every command passes `--env-file stack.env`.

Check the difference. The first command warns that `NAS_ADDR` is not set, and the second prints nothing on stderr:

```bash
docker compose -f media-stack-gluetun.yml config >/dev/null
docker compose --env-file stack.env -f media-stack-gluetun.yml config >/dev/null
```

So a value can sit in `stack.env` and still reach nothing unless you pass the flag.

In a test, `docker compose restart` kept the old value of a changed variable in the container, and `docker compose up -d` recreated the container with the new value. A whole-stack `up -d` after you edit `stack.env` recreates the services that receive a changed variable.

## A container that shares gluetun's network

qBittorrent sets `network_mode: service:gluetun`. It joins gluetun's network namespace, so it has no interface or address of its own, and all its traffic leaves through gluetun. Three consequences follow.

- Gluetun publishes qBittorrent's WebUI port, 8080. The qbittorrent service has no `ports:` entry.
- Every other container reaches qBittorrent at `gluetun:8080`. The name `qbittorrent` does not resolve on `media-net`.
- The compose file uses `depends_on` with `condition: service_healthy`, so qBittorrent starts only after gluetun reports healthy. Gluetun's health check is `/gluetun-entrypoint healthcheck`, the same command as the `HEALTHCHECK` line in the gluetun Dockerfile.

Check it with `docker network inspect media-net`. It lists gluetun and does not list qbittorrent. A test with two containers, one using `network_mode: service:` of the other, gave the same result and showed that the second name did not resolve from a third container on the network.

The gluetun wiki says containers connected to gluetun lose their connection when gluetun restarts. The same test showed it. After the first container stopped or restarted, the second one had only a loopback interface until it restarted too. Restart qBittorrent after you restart gluetun.

## Test first with Tdarr

A Tdarr plugin run rewrites files. The Tdarr documentation says Tdarr transcodes into the cache folder and then copies the result back into the source library, replacing the original file. The Tdarr tutorial in the 3.14.00 web UI says the same, and adds that you accept a processed file with the actions button in the Staging section. A wrong plugin input can remove audio or subtitles you wanted, and you cannot undo that without a backup. The plugins in [tdarr.md](tdarr.md) have a guard. The audio plugin cancels when it would remove every audio track. A guard does not catch a subtitle list that omits a language you care about.

The workflow that follows from this:

1. Copy one title with several tracks into a folder that no media application uses.
2. Point one Tdarr library at that folder only.
3. Record the tracks and a checksum of the video stream before and after, with the two commands in [tdarr.md](tdarr.md).
4. Keep automatic acceptance off, and accept the result by hand after you compare.
5. Move to one real folder only after the copy comes out right.

The checksum comparison shows whether the video packets changed. Both plugins copy streams with `-c copy`, so an unchanged video checksum is the expected result. A test with `ffmpeg` showed that removing an audio and a subtitle stream with `-c copy` left the video checksum identical. A changed checksum means something else touched the file.

## Why the media file is not a Swarm stack

`media-stack-gluetun.yml` is a plain Compose file. `docker stack config -c media-stack-gluetun.yml` rejects it with the message `services.qbittorrent.depends_on must be a list`. The file needs the long form of `depends_on` for the health condition. It also uses `network_mode: service:gluetun` and a `devices` entry for `/dev/net/tun`, and the Docker CLI source lists both keys as unsupported properties for `docker stack deploy`. These features are what make the VPN setup work, so the file stays Compose-only.

`nginx-proxy-manager.yml` has none of them, so it passes both `docker stack config` and `docker compose config`.
