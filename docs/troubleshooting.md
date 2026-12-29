# Troubleshooting

Start with the state of the stack, then read the log of the container that fails:

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml ps
docker logs --tail 100 <container>
```

Add `-f media-stack-no-nfs.override.yml` to every compose command if you use the override.

## Compose problems

### Compose says a variable is not set

A message such as `The "NAS_ADDR" variable is not set. Defaulting to a blank string.` means the command ran without `--env-file stack.env`. Compose reads `${VAR}` expressions in the top-level `volumes` and `secrets` sections from the shell and from `--env-file`, and it fills the name-only `environment:` entries from the same two places. Add the flag to the command. Without it the containers get none of the values in `stack.env`, the NFS mounts for Sonarr, Radarr, Prowlarr, Tdarr and Cleanuparr fail, and every path under `APPDATA_DIR` falls back to `/mnt/docker`.

With the non-NFS override, an unset `NAS_ADDR` still prints the warning, because the base file contains the expression. It does no harm. Set any value in `stack.env` to silence it.

### Compose cannot find stack.env

Every service with `env_file: stack.env` needs the file next to the compose file. Create it with `cp stack.env.example stack.env`.

### A network is declared external but not found

Create the networks first, as [install.md](install.md) shows. The media file needs `media-net` and `monitoring`. The Nginx Proxy Manager file needs `media-net` and `proxy-net`.

### Compose rejects the file as invalid

Check `docker compose version`. The inline `configs` entry for Jellyfin needs Compose 2.23.1 or later. An older version rejects the whole file.

### docker stack deploy fails with "depends_on must be a list"

`media-stack-gluetun.yml` is a plain Compose file and cannot run as a Swarm stack. Use `docker compose`. Only `nginx-proxy-manager.yml` is a stack file.

### Compose creates no containers because the Recyclarr password file is missing

While `${APPDATA_DIR}/recyclarr/recyclarr_password.txt` is missing, Compose creates no containers at all. Create the file, as [recyclarr.md](recyclarr.md) shows, and run `up -d` again. Alternatively, name every other service in `up -d` and add recyclarr later.

### up -d prints "container gluetun is unhealthy"

Every service except qBittorrent keeps running, and `up -d` exits with status 1 after about 90 seconds. Gluetun is not healthy because it cannot connect to the VPN. Read its log:

```bash
docker logs gluetun
```

`AUTH_FAILED` in the log means the VPN credentials are wrong. Correct `OPENVPN_USER` and `OPENVPN_PASSWORD` in `stack.env`, with the OpenVPN-specific username for ProtonVPN, and run `up -d` again. [VPN and qBittorrent](#vpn-and-qbittorrent) below lists other causes.

### up -d fails with "failed to populate volume" and "connection timed out"

Compose could not mount one of the seven NFS volumes, and no container starts. `NAS_ADDR` or the export path in `APPDB_EXPORT` is wrong, or the NAS does not export that directory to this host. Fix the values in `stack.env` and create the export directories, as [install.md](install.md#with-a-nas) describes. If you have no NAS, remove the failed volumes with `docker compose --env-file stack.env -f media-stack-gluetun.yml down -v` and start again with `-f media-stack-no-nfs.override.yml`, as [install.md](install.md) shows.

## VPN and qBittorrent

### gluetun is unhealthy or restarts

```bash
docker logs gluetun
ls -l /dev/net/tun
```

- The log names the cause. Check your credentials first. For ProtonVPN, `OPENVPN_USER` is the OpenVPN-specific user name from your Proton account page.
- `/dev/net/tun` must exist on the host.
- A hostname in `SERVER_HOSTNAMES` that is no longer in gluetun's server data leaves gluetun unusable, according to the gluetun wiki. Empty the variable or pick a hostname from the list in [install.md](install.md).
- Make sure `VPN_SERVICE_PROVIDER` and `VPN_TYPE` match the account. Other providers need other variables.

### qBittorrent does not start

qBittorrent waits until gluetun reports healthy. Fix gluetun first.

### qBittorrent has no connection after gluetun restarted

qBittorrent shares gluetun's network. The gluetun wiki says containers connected to gluetun lose their connection when gluetun restarts. In a test with two containers, a restart of the first left the second with only a loopback interface until the second restarted too. Restart qBittorrent:

```bash
docker restart qbittorrent
```

### Sonarr, Radarr or Cleanuparr cannot connect to qBittorrent

Use the host name `gluetun` and port `8080`. The name `qbittorrent` has no address of its own on `media-net`. This lists gluetun and does not list qbittorrent:

```bash
docker network inspect media-net
```

### The qBittorrent WebUI does not open

Gluetun publishes port 8080, not qBittorrent. Check that gluetun is healthy and that nothing else on the host uses port 8080.

## Files and permissions

### Permission errors or a read-only database

- The directories under `APPDATA_DIR` must belong to the users the containers run as, which [install.md](install.md) lists. Run `sudo chown -R 1000:1000 "${APPDATA_DIR:?}"` if you use 1000.
- `PUID` and `PGID` apply to qBittorrent, Prowlarr, Radarr, Sonarr, Bazarr and Tdarr. Recyclarr and Cleanuparr have their users written into the compose file, and Jellyfin runs as root.
- Jellyfin runs as root and ignores `PUID`. On an NFS share that squashes root, the squashed user must be able to read your media.

### Jellyfin finds no media

- Jellyfin sees the media volume at `/media`, not `/data`. Add libraries at `/media/movies` and `/media/tv`.
- Check the host permissions with `ls -la "$APPDATA_DIR/media"`.
- Jellyfin's real-time monitoring uses inotify, which NFS does not support, according to the Jellyfin troubleshooting page. Use scheduled library scans for media on NFS.

### Jellyfin logs "database is locked"

See [lessons.md](lessons.md). The compose file already sets a retry mode, and the page explains what else to try.

### The Tdarr or Cleanuparr UI stalls

Their SQLite databases sit on NFS by default. See [lessons.md](lessons.md) for the cause and for how to measure it.

## Applications

### Recyclarr exits right after it starts

```bash
docker logs recyclarr
```

The server exits when `RECYCLARR_API_KEY` is missing or shorter than 32 characters, and it does not start when the password file is unreadable or the password is shorter than 12 characters. In a test, each of these cases ended with a one-line `Server startup failed` message in the log. Recyclarr also fails to load the config when `SONARR_API_KEY` or `RADARR_API_KEY` is empty.

### An exporter shows no data

Run the checks in [monitoring.md](monitoring.md). An Exportarr container needs an API key and exits without one. The qBittorrent exporter needs a valid `QBITTORRENT_API_KEY`. On the first start the Exportarr containers can restart a few times until the apps have written `config.xml`.

### Transcoding is slow

The compose file maps no GPU, so Jellyfin transcodes on the CPU. Prefer direct play, or add a `devices:` entry and enable hardware acceleration.

### Certificate requests fail in Nginx Proxy Manager

Confirm that ports 80 and 443 reach the node that runs NPM, and that the A records point at your public address. The certificate dialog in NPM 2.17.1 has a Test button that checks whether the domain reaches your NPM instance. Read the NPM log with `docker service logs npm_npm` on Swarm or `docker logs <container>` with plain Compose.
