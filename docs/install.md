# Install

This page takes a fresh Linux host to a running stack. It covers plain Compose, which is the supported way to run `media-stack-gluetun.yml`. Nginx Proxy Manager has its own page, [nginx-proxy-manager.md](nginx-proxy-manager.md).

## Requirements

- A Linux host with Docker Engine. The Nginx Proxy Manager file sets `start_interval` on its health check. Docker added that field in Engine 25.0, which uses Engine API 1.44, so that file needs Engine 25.0 or later. The media file does not use `start_interval`.
- Docker Compose 2.23.1 or later. The Jellyfin database settings use an inline `configs` entry with `content`. Compose 2.23.0 rejects the media file with `Additional property content is not allowed`, and 2.23.1 renders it.
- The `/dev/net/tun` device and the `/lib/modules` directory on the host. The gluetun service maps the first and mounts the second read-only.
- An account with a VPN provider that gluetun supports. These docs cover ProtonVPN over OpenVPN, which is the default in the compose file. You bring your own account.
- Disk space for your media and for the application data.

Check the versions:

```bash
docker version --format '{{.Server.Version}}'
docker compose version --short
ls -l /dev/net/tun
```

## 1. Get the files

Clone this repository as the README shows, change into the directory, and copy the example environment file:

```bash
cp stack.env.example stack.env
```

Compose names the project after the directory, so the volumes it creates start with `jellyfin-arr-stack_`. Use `docker compose -p` if you want another prefix, and use the same `-p` on every command.

## 2. Create the networks

The media file declares two external networks, `media-net` and `monitoring`. Compose stops with `network ... declared as external, but could not be found` until both exist. The Nginx Proxy Manager file declares `media-net` and `proxy-net`.

On a single host without Swarm, plain bridge networks are enough. Create `proxy-net` as well if you plan to run Nginx Proxy Manager with plain Compose:

```bash
docker network inspect media-net >/dev/null 2>&1 || docker network create media-net
docker network inspect monitoring >/dev/null 2>&1 || docker network create monitoring
docker network inspect proxy-net >/dev/null 2>&1 || docker network create proxy-net
```

If you run Nginx Proxy Manager as a Swarm service, create attachable overlay networks on a manager node instead of bridge networks. The Docker documentation says `--attachable` lets standalone containers and Swarm services connect to an overlay network, so containers that `docker compose` starts on a swarm node can join them too.

```bash
docker swarm init   # only if this node is not in a swarm yet
docker network inspect media-net >/dev/null 2>&1 || docker network create -d overlay --attachable media-net
docker network inspect monitoring >/dev/null 2>&1 || docker network create -d overlay --attachable monitoring
docker network inspect proxy-net >/dev/null 2>&1 || docker network create -d overlay --attachable proxy-net
```

## 3. Edit stack.env

Open `stack.env` and set at least these values.

- `TZ`, `PUID` and `PGID`. Run `id` to find your user and group IDs.
- `OPENVPN_USER` and `OPENVPN_PASSWORD` from your VPN account.
- `APPDATA_DIR` if you do not want `/mnt/docker`.
- `NAS_ADDR` and `APPDB_EXPORT` if you use the NFS volumes. Keep a value in `NAS_ADDR` even without a NAS.
- `RECYCLARR_API_KEY`. Generate a random key with `openssl rand -hex 32`. Keep the placeholders for `SONARR_API_KEY` and `RADARR_API_KEY` until those apps have started, as [recyclarr.md](recyclarr.md) describes.

The README lists every variable. The file stays on the host and `.gitignore` excludes it.

Every `docker compose` command for the media stack needs `--env-file stack.env`. Compose fills in `${VAR}` expressions in the top-level `volumes` and `secrets` sections from the shell and from `--env-file`, and it fills the variables that each service names under `environment:` from the same two places. Without the flag, the containers get none of the values in `stack.env`, compose prints `The "NAS_ADDR" variable is not set. Defaulting to a blank string.` and every `${APPDATA_DIR}` path falls back to `/mnt/docker`.

### VPN provider and server

The compose file reads `VPN_SERVICE_PROVIDER` and `VPN_TYPE` and defaults to `protonvpn` and `openvpn`. This repository documents only that combination. Other providers and WireGuard need different variables, which the [gluetun wiki](https://github.com/qdm12/gluetun-wiki) lists per provider. Add each new name to the gluetun `environment:` list as well, because a variable in `stack.env` alone does not reach the container.

For ProtonVPN, `OPENVPN_USER` is the OpenVPN-specific username from your Proton account page, not your account login. The [gluetun wiki page for ProtonVPN](https://github.com/qdm12/gluetun-wiki/blob/main/setup/providers/protonvpn.md) says the same.

`SERVER_HOSTNAMES` limits gluetun to the servers you name. Leave it empty unless you need one server. The gluetun wiki calls it the narrowest filter. It warns that if a hostname you set disappears from gluetun's server data after an update, the container no longer works until you change the filter. List the current hostnames with the command from the [gluetun wiki](https://github.com/qdm12/gluetun-wiki/blob/main/setup/servers.md), and replace `/yourpath` with a directory on the host that you bind mount at `/gluetun`:

```bash
docker run --rm -v /yourpath:/gluetun qmcgaw/gluetun format-servers -protonvpn
```

The command prints a Markdown table with a hostname column and a port forwarding column.

### Port forwarding

The compose file does not turn on VPN port forwarding. Gluetun leaves `VPN_PORT_FORWARDING` off unless `stack.env` sets it to `on`. For ProtonVPN over OpenVPN, the gluetun wiki says to append `+pmp` to the username as well, for example `your_vpn_username+pmp`. ProtonVPN forwards a random port, and gluetun writes it to its log. A fixed `FIREWALL_VPN_INPUT_PORTS` value cannot follow a random port.

## 4. Create the directories

The services keep their data under `APPDATA_DIR`, except gluetun, which uses the named volume `gluetun_data`, and the NFS volumes described below. Export it first if you changed it, then create the tree:

```bash
export APPDATA_DIR="${APPDATA_DIR:-/mnt/docker}"
sudo mkdir -p "${APPDATA_DIR:?}"/{jellyfin/{config,cache},sonarr,radarr,prowlarr,qbittorrent,jellyseerr/config,bazarr,recyclarr,tdarr/cache,media/{movies,tv,downloads/{complete,incomplete}}}
```

Give the tree to the user that the containers run as. The example uses 1000:1000, so replace it with your `PUID:PGID`:

```bash
sudo chown -R 1000:1000 "${APPDATA_DIR:?}"
```

Not every service reads `PUID` and `PGID`.

| Service | Runs as |
| --- | --- |
| qbittorrent, prowlarr, radarr, sonarr, bazarr, tdarr | `PUID` and `PGID` from `stack.env` |
| recyclarr | `user: "1000:1000"` in the compose file. The Recyclarr documentation says the image does not support `PUID` and `PGID` |
| cleanuparr | `PUID=1000` and `PGID=1000` in its `environment` block. The image has no default user, so it starts as root |
| jellyseerr | UID 1000, the `node` user that the Seerr image sets |
| jellyfin | root, because the compose file sets no `user:` line and the image has no default user |

If you change `PUID` and `PGID`, also change the `user:` line of recyclarr and the two values in the cleanuparr block, and use the same IDs in the `chown` command.

The seven NFS volumes need directories on the NAS, not here. Pick one setup.

- With a NAS, follow the steps under [With a NAS](#with-a-nas) to create the export directories.
- Without a NAS, use the override and create the local directories as shown in the next section.

## 5. Choose the volume setup and start

`media-stack-gluetun.yml` mounts seven volumes over NFS. They hold the Sonarr, Radarr and Prowlarr config, the Tdarr server, configs and logs, and the Cleanuparr config, because these apps keep SQLite databases there. [lessons.md](lessons.md) explains why they sit on a separate share.

### With a NAS

Set `NAS_ADDR` and `APPDB_EXPORT` in `stack.env`. Create the export directories first. [tdarr.md](tdarr.md) and [cleanuparr.md](cleanuparr.md) have the commands for theirs. For Sonarr, Radarr and Prowlarr, run this on the NAS with your export path and your `PUID:PGID`:

```bash
sudo mkdir -p /mnt/appdata/appdb/{sonarr,radarr,prowlarr}
sudo chown 1000:1000 /mnt/appdata/appdb/{sonarr,radarr,prowlarr}
```

Then start:

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml up -d
```

### Without a NAS

`media-stack-no-nfs.override.yml` replaces those seven volumes with bind mounts under `APPDATA_DIR`. Create the directories, then start with both files:

```bash
sudo mkdir -p "${APPDATA_DIR:?}"/tdarr/{server,configs,logs} "${APPDATA_DIR:?}"/cleanuparr/config
sudo chown -R 1000:1000 "${APPDATA_DIR:?}"/tdarr "${APPDATA_DIR:?}"/cleanuparr
docker compose --env-file stack.env -f media-stack-gluetun.yml -f media-stack-no-nfs.override.yml up -d
```

Keep `NAS_ADDR` in `stack.env` even without a NAS. The base file still contains the `${NAS_ADDR}` expression, and an unset variable only produces a warning, but the warning is noise.

Docker fixes a volume's options when it creates the volume. If you started the stack before and now switch between NFS and the override, stop the stack and remove the seven volumes first. List them with `docker volume ls`. Without that, Compose notices the changed volume and asks whether to recreate it. If you answer no, or run Compose without a terminal, it keeps the old volume.

Pass the same `-f` files to every later command, including `down`, `logs` and `pull`.

### Recyclarr needs a password file first

The recyclarr service reads its web UI password from a file on the host. Create the file before the first `up`. While the file is missing, Compose creates no containers at all, not only recyclarr. If you want to start before you have the file, name every other service in `up -d` and add recyclarr later. `docker compose --env-file stack.env -f media-stack-gluetun.yml config --services` lists the service names. [recyclarr.md](recyclarr.md) has the steps for the file.

## 6. Check that it runs

With wrong or placeholder VPN credentials, `up -d` exits with status 1 after about 90 seconds and prints `container gluetun is unhealthy`. Every service except qBittorrent keeps running. [troubleshooting.md](troubleshooting.md) explains how to read the cause.

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml ps
```

Add `-f media-stack-no-nfs.override.yml` if you use it. The services with a health check show `healthy` after their start period. The qbittorrent container starts only after gluetun reports healthy. Recyclarr and Tdarr use health checks built into their images. The three Exportarr containers have none, so they show only `running`.

If a container restarts, read its log with `docker logs <name>`. [troubleshooting.md](troubleshooting.md) covers the common causes.

Then confirm that qBittorrent leaves through the VPN. This prints the address the container uses on the internet, and it must differ from your home address:

```bash
docker exec qbittorrent curl -s https://ifconfig.me/ip
```

Continue with [services.md](services.md) to configure the applications.

## Why this is not a Swarm stack

`docker stack config` rejects `media-stack-gluetun.yml`. Docker 29.2.1 stops at the first problem with `services.qbittorrent.depends_on must be a list`, because the file uses the long form of `depends_on` with a health condition. The file also uses `network_mode: service:gluetun` and `devices`. The Docker CLI source lists both keys as unsupported properties for `docker stack deploy`. Only `nginx-proxy-manager.yml` passes `docker stack config`, and it also passes `docker compose config`.
