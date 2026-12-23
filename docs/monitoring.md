# Monitoring

The stack runs four Prometheus exporters. It does not run Prometheus. You point your own Prometheus, or any scraper that understands the Prometheus format, at the exporters.

## The exporters

| Container | Reports on | Scrape target on the `monitoring` network |
| --- | --- | --- |
| `exportarr-sonarr` | Sonarr | `exportarr-sonarr:9707` |
| `exportarr-radarr` | Radarr | `exportarr-radarr:9707` |
| `exportarr-prowlarr` | Prowlarr | `exportarr-prowlarr:9707` |
| `qbittorrent-exporter` | qBittorrent | `qbittorrent-exporter:8090` |

Every exporter serves its metrics at `/metrics`. None of them publishes a port on the host, so only containers on `media-net` or `monitoring` can reach them. Each exporter has an alias on the `monitoring` network, and each also joins `media-net` so it can reach its app by name, for example `http://sonarr:8989`.

The three Exportarr containers run `ghcr.io/onedr0p/exportarr:v2.3.0`. Each reads its app's API key from the app's `config.xml`. It mounts the app's existing config volume read-only at `/config` and sets `CONFIG=/config/config.xml`. The Exportarr README for v2.3.0 lists `CONFIG` as the path to the app's `config.xml`. No Sonarr, Radarr or Prowlarr key sits in the compose file or in `stack.env`. Exportarr reads the file when it starts, so if you regenerate an app's API key, restart its exporter to load the new key. The image has no shell and no health check, so `docker compose ps` shows these containers as `running` only.

`qbittorrent-exporter` runs `ghcr.io/martabal/qbittorrent-exporter:v2.0.4`. qBittorrent shares gluetun's network and has no address of its own, so the exporter reaches the WebUI at `http://gluetun:8080`. Its health check calls `/healthz`, which the exporter answers without querying qBittorrent.

## Point Prometheus at them

Prometheus must share the `monitoring` network to resolve the aliases. This scrape configuration covers all four exporters. Save it as `prometheus.yml`:

```yaml
global:
  scrape_interval: 60s

scrape_configs:
  - job_name: exportarr
    static_configs:
      - targets:
          - exportarr-sonarr:9707
          - exportarr-radarr:9707
          - exportarr-prowlarr:9707

  - job_name: qbittorrent
    static_configs:
      - targets:
          - qbittorrent-exporter:8090
```

To try it on the same host, start a Prometheus container on that network:

```bash
docker run -d --name prometheus --network monitoring \
  -v "$PWD/prometheus.yml:/etc/prometheus/prometheus.yml:ro" \
  -p 127.0.0.1:9090:9090 prom/prometheus:v3.17.0
```

Open `http://localhost:9090/targets` on that host. All four targets should read `UP`. If your monitoring stack already runs elsewhere, attach its collector to the `monitoring` network and keep the same targets. Both networks must exist on that host, as [install.md](install.md) describes.

When you finish the test, remove the Prometheus container:

```bash
docker rm -f prometheus
```

## Create the qBittorrent API key

The exporter in the compose file authenticates with a qBittorrent WebUI API key. The qBittorrent changelog lists "Add support for authenticating via API key" under version 5.2.0. The exporter's documentation shows `QBITTORRENT_API_KEY` for qBittorrent 5.2.0 and later, and `QBITTORRENT_USERNAME` and `QBITTORRENT_PASSWORD` for older versions. With an older qBittorrent, put those two variables in `stack.env` and leave the key as it is.

Create the key after qBittorrent is running. The first start uses the placeholder from `stack.env.example`.

1. Sign in to qBittorrent as [services.md](services.md) describes, open Options and select the WebUI tab.
2. In the API Key section, generate a key and copy it.
3. Set `QBITTORRENT_API_KEY` in `stack.env` to that key.
4. Recreate only the exporter:

   ```bash
   docker compose --env-file stack.env -f media-stack-gluetun.yml up -d --force-recreate qbittorrent-exporter
   ```

Keep a non-empty `QBITTORRENT_API_KEY` in `stack.env` at all times. The exporter's documented defaults for the user name and password are `admin` and `adminadmin`, and qBittorrent has a setting that bans a client after repeated failed logins.

The API Key section of qBittorrent has a rotate button. After you rotate the key, update `stack.env` and recreate the exporter again.

Changing `stack.env` also changes the configuration of every other service that reads it. The next `up -d` for the whole stack recreates those services, including gluetun, which restarts the VPN session. Name the exporter in the command, as above, to avoid that.

## Check the exporters

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml ps
docker logs exportarr-sonarr
docker logs qbittorrent-exporter
docker exec sonarr curl -sf http://exportarr-sonarr:9707/metrics | head
docker exec sonarr curl -sf http://qbittorrent-exporter:8090/metrics | head
```

The `curl` commands run in the Sonarr container, which is on `media-net`, has curl, and reaches the exporters there. Repeat them from `radarr` for `exportarr-radarr` and from `prowlarr` for `exportarr-prowlarr`.

Exportarr requires an API key and validates it when it starts. A container without one prints a usage error and exits with status 1. On the first start the Exportarr containers restart a few times until each app has written its `config.xml`, then they recover. If an exporter keeps restarting after the apps are up, read its log with `docker logs`. The qBittorrent exporter's health check stays green with a wrong key, because its README says `/healthz` returns `200 OK` without querying qBittorrent. When the qBittorrent metrics are missing, read `docker logs qbittorrent-exporter` and the `/metrics` output.
