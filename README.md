# jellyfin-arr-stack

A Docker Compose setup for a self-hosted media server. `media-stack-gluetun.yml` runs 16 containers. They are Jellyfin, Seerr, Sonarr, Radarr, Prowlarr, FlareSolverr, Bazarr, qBittorrent behind a gluetun VPN gateway, Recyclarr, Cleanuparr, Tdarr and four Prometheus exporters. `nginx-proxy-manager.yml` adds an optional reverse proxy. It passes `docker stack config` as a Swarm stack file and `docker compose config` as a plain Compose file. `media-stack-no-nfs.override.yml` swaps seven NFS volumes for local directories.

This is the configuration the author runs, with host-specific values turned into variables. You bring your own VPN account, and the stack ships no media and no indexers.

## Architecture

```mermaid
flowchart LR
  NPM["Nginx Proxy Manager<br/>ports 80, 81, 443<br/>optional second file"]
  subgraph media["media-net"]
    JF[Jellyfin]
    SE[Seerr]
    ARR["Sonarr and Radarr"]
    PR[Prowlarr]
    FS[FlareSolverr]
    BZ[Bazarr]
    RC[Recyclarr]
    CU[Cleanuparr]
    TD[Tdarr]
    EX["Exportarr x3<br/>qBittorrent exporter"]
    subgraph vpn["gluetun network namespace"]
      GT["gluetun<br/>publishes 8080"]
      QB[qBittorrent]
    end
  end
  NPM --> JF
  NPM --> SE
  SE --> JF
  SE --> ARR
  PR --> FS
  PR --> ARR
  BZ --> ARR
  RC --> ARR
  CU --> ARR
  CU --> GT
  TD --> ARR
  ARR --> GT
  EX -.-> ARR
  EX -.-> PR
  EX -.-> GT
  GT --- QB
  GT ==>|VPN tunnel| NET((Internet))
  PROM["Your Prometheus<br/>monitoring network"] -.-> EX
```

An arrow means one service calls another. Dotted arrows are metrics scrapes. Jellyfin, Sonarr, Radarr, Bazarr, qBittorrent and Tdarr mount the same media volume. NPM also joins `proxy-net` for other web applications.

## Services

| Service | Image | Published ports | Purpose |
| --- | --- | --- | --- |
| `gluetun` | `qmcgaw/gluetun:latest` | 8080 | VPN gateway and qBittorrent WebUI port |
| `qbittorrent` | `lscr.io/linuxserver/qbittorrent:5.3.1_v2.1.3-ls491` | through gluetun | Torrent client inside gluetun's network |
| `prowlarr` | `lscr.io/linuxserver/prowlarr:3.1.0.5799-ls170` | 9696 | Indexer manager |
| `flaresolverr` | `ghcr.io/flaresolverr/flaresolverr:v3.5.2` | none | Cloudflare challenge solver for Prowlarr |
| `sonarr` | `lscr.io/linuxserver/sonarr:4.0.20.3014-ls7` | 8989 | TV library manager |
| `radarr` | `lscr.io/linuxserver/radarr:7.0.3.10918-ls328` | 7878 | Movie library manager |
| `bazarr` | `lscr.io/linuxserver/bazarr:1.6.3` | 6767 | Subtitles |
| `recyclarr` | `ghcr.io/recyclarr/recyclarr:9.2.0` | 7982 | Syncs TRaSH Guides profiles into Sonarr and Radarr |
| `jellyseerr` | `ghcr.io/seerr-team/seerr:v3.5.2` | 5055 | Media requests, runs Seerr |
| `jellyfin` | `jellyfin/jellyfin:12.4` | 8096, 8920, 7359/udp | Media server |
| `tdarr` | `ghcr.io/haveagitgat/tdarr:3.14.00` | 8265, 8266 | Library track cleanup |
| `cleanuparr` | `ghcr.io/cleanuparr/cleanuparr:2.11.5` | 11011 | Removes stalled and failed downloads |
| `exportarr-sonarr`, `-radarr`, `-prowlarr` | `ghcr.io/onedr0p/exportarr:v2.3.0` | none | Prometheus metrics |
| `qbittorrent-exporter` | `ghcr.io/martabal/qbittorrent-exporter:v2.0.4` | none | Prometheus metrics |
| `npm`, in its own file | `jc21/nginx-proxy-manager:2.17.1` | 80, 81, 443 | Reverse proxy with Let's Encrypt |

## Quick start

You need Docker Compose 2.23.1 or later, `/dev/net/tun` on the host, and an account with a VPN provider that gluetun supports. The default is ProtonVPN over OpenVPN. The optional Nginx Proxy Manager file also needs Docker Engine 25.0 or later. The setup has a shared part and then two paths. One path expects an NFS export for the Sonarr, Radarr, Prowlarr, Tdarr and Cleanuparr databases. The other needs no NAS.

### Shared setup

```bash
git clone https://github.com/julian-heidt/jellyfin-arr-stack.git && cd jellyfin-arr-stack
docker network create media-net && docker network create monitoring
cp stack.env.example stack.env
nano stack.env                     # or your editor
export APPDATA_DIR=/mnt/docker     # use the value from stack.env
for dir in jellyfin/config jellyfin/cache sonarr radarr prowlarr qbittorrent jellyseerr/config \
  bazarr recyclarr tdarr/cache media/movies media/tv media/downloads/complete \
  media/downloads/incomplete; do
  sudo mkdir -p "${APPDATA_DIR:?}/$dir"
done
sudo chown -R 1000:1000 "${APPDATA_DIR:?}"
```

In `stack.env`, set `TZ`, `PUID`, `PGID`, `OPENVPN_USER`, `OPENVPN_PASSWORD`, `APPDATA_DIR`, `NAS_ADDR` and `RECYCLARR_API_KEY`. Generate the Recyclarr key with `openssl rand -hex 32`. Keep a value in `NAS_ADDR` even if you have no NAS, because the compose file still reads it. The Sonarr and Radarr keys exist only after those apps have started, so keep their placeholders for now.

Then create the Recyclarr password file. This step is required. While the file is missing, `docker compose up` creates no containers. The commands are in [docs/recyclarr.md](docs/recyclarr.md), section "The password file".

### With a NAS

Create the export directories on the NAS first, including `sonarr`, `radarr` and `prowlarr` as [docs/install.md](docs/install.md#with-a-nas) shows. [docs/tdarr.md](docs/tdarr.md#on-a-nas) and [docs/cleanuparr.md](docs/cleanuparr.md#create-the-config-directory) have the commands, and [docs/install.md](docs/install.md) has the full steps. Then start the stack:

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml up -d
```

### Without a NAS

The override replaces the seven NFS volumes with bind mounts under `APPDATA_DIR`. If you already ran the NAS command above, run `docker compose --env-file stack.env -f media-stack-gluetun.yml down -v` first. Compose otherwise keeps the NFS volumes. Then run these commands instead of the NAS command:

```bash
for dir in tdarr/server tdarr/configs tdarr/logs cleanuparr/config; do
  sudo mkdir -p "${APPDATA_DIR:?}/$dir"
done
sudo chown -R 1000:1000 "${APPDATA_DIR:?}"
docker compose --env-file stack.env -f media-stack-gluetun.yml -f media-stack-no-nfs.override.yml up -d
```

Pass both `-f` flags to every later command.

### After the start command

With wrong or placeholder VPN credentials, `up -d` exits with status 1 after about 90 seconds and prints `container gluetun is unhealthy`. Every service except qBittorrent keeps running. Read `docker logs gluetun`, correct `stack.env`, and run the same `up -d` again. Then follow [docs/services.md](docs/services.md) to set up the applications.

## Configuration

Copy `stack.env.example` to `stack.env`. Every compose command needs `--env-file stack.env`. Each service receives only the variables named in its `environment:` block, and the VPN credentials go to gluetun only.

| Variable | Default | Purpose |
| --- | --- | --- |
| `APPDATA_DIR` | `/mnt/docker` | Host directory for the service data. gluetun uses a named volume instead |
| `APPDB_EXPORT` | `/mnt/appdata/appdb` | NFS export path for the Sonarr, Radarr, Prowlarr, Tdarr and Cleanuparr volumes |
| `NAS_ADDR` | none | NFS server address. The example uses `192.0.2.10` |
| `TZ` | none, `Etc/UTC` fallback in Cleanuparr | Time zone for the services that read it |
| `PUID`, `PGID` | none, example `1000` | User and group of the LinuxServer images and Tdarr |
| `UMASK` | none, example `002` | File creation mask for the LinuxServer images |
| `VPN_SERVICE_PROVIDER` | `protonvpn` | Provider that gluetun connects to |
| `VPN_TYPE` | `openvpn` | VPN protocol |
| `OPENVPN_USER`, `OPENVPN_PASSWORD` | none | VPN credentials |
| `SERVER_HOSTNAMES` | empty | Optional gluetun server filter |
| `FIREWALL_VPN_INPUT_PORTS` | unset | Optional extra ports gluetun accepts from the VPN |
| `JELLYFIN_PublishedServerUrl` | unset | Address Jellyfin gives clients that discover it. Set it only to a real address |
| `RECYCLARR_AUTH_USERNAME` | `notadmin` | Recyclarr web UI user name |
| `RECYCLARR_API_KEY` | none | Recyclarr server key, at least 32 characters |
| `SONARR_API_KEY`, `RADARR_API_KEY` | none | Keys that `recyclarr.yml` reads |
| `QBITTORRENT_API_KEY` | none | qBittorrent WebUI key for the exporter |
| `NPM_NODE` | set it yourself | Swarm node that runs Nginx Proxy Manager. Export it in the shell before `docker stack deploy`, because the compose file's built-in fallback is a placeholder default; set your own |

The Recyclarr web UI password is not a variable. It is a file at `${APPDATA_DIR}/recyclarr/recyclarr_password.txt`.

## What this is not

- It is not a one-click installer. You edit a variable file, create directories and read the setup pages.
- It is not a Swarm stack. Docker 29.2.1 rejects `media-stack-gluetun.yml` in `docker stack config`, so run it with `docker compose`. Only `nginx-proxy-manager.yml` passes `docker stack config`, and it also passes `docker compose config`.
- It does not provide a VPN. You bring your own account. The docs cover ProtonVPN over OpenVPN only.
- It provides no media and no indexers. You choose what to download and you are responsible for following the law where you live and your VPN provider's terms.
- It does not pin everything. Gluetun uses the `latest` tag, and `scripts/validate.sh` says so.

## Documentation

- [Install](docs/install.md) and [service setup](docs/services.md)
- [Nginx Proxy Manager](docs/nginx-proxy-manager.md)
- [Tdarr](docs/tdarr.md), [Recyclarr](docs/recyclarr.md) and [Cleanuparr](docs/cleanuparr.md)
- [Monitoring](docs/monitoring.md)
- [Security](docs/security.md), [troubleshooting](docs/troubleshooting.md) and [operations](docs/operations.md)
- [Lessons](docs/lessons.md) covers Jellyfin database locks, SQLite on NFS and a test-first Tdarr workflow

Run `bash scripts/validate.sh` to render the compose files and scan the repository for private values. CI runs it on pushes to `main` and on pull requests.

## Contributing, security and license

This repository is a generated mirror. Read [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request. Report vulnerabilities as [SECURITY.md](SECURITY.md) describes. The code and documentation are under the [MIT license](LICENSE).
