# Services: first-run setup

Each section starts after `docker compose ... ps` shows the service running. Replace `your-server-ip` with the address of your host. Apart from Jellyfin and Seerr, keep these interfaces on your local network. [security.md](security.md) explains why.

The containers reach each other by container name on `media-net`, for example `http://sonarr:8989`. The name `gluetun` is the one exception that matters, and the qBittorrent section explains it.

## Where the media lives

One host directory, `${APPDATA_DIR}/media`, is mounted under two names.

| Service | Mount point | Use |
| --- | --- | --- |
| qbittorrent, sonarr, radarr, bazarr, tdarr | `/data` | Downloads and libraries |
| jellyfin | `/media` | Libraries, read by Jellyfin |

Use these folders so the paths match across services.

| Folder under `media` | Inside Sonarr, Radarr, qBittorrent | Inside Jellyfin |
| --- | --- | --- |
| `tv` | `/data/tv` | `/media/tv` |
| `movies` | `/data/movies` | `/media/movies` |
| `downloads/complete` | `/data/downloads/complete` | `/media/downloads/complete`, not a library |
| `downloads/incomplete` | `/data/downloads/incomplete` | `/media/downloads/incomplete`, not a library |

Sonarr, Radarr and qBittorrent share one mount, so a finished download can be moved or linked inside one filesystem.

## Jellyfin

Open `http://your-server-ip:8096`.

1. Complete the setup wizard and create the admin account.
2. Add a movie library at `/media/movies` and a TV library at `/media/tv`.
3. Leave hardware acceleration off. The compose file maps no GPU device, so Jellyfin transcodes on the CPU. To use a GPU, add a `devices:` entry to the `jellyfin` service and follow the [Jellyfin hardware acceleration page](https://jellyfin.org/docs/general/post-install/transcoding/hardware-acceleration).

The compose file publishes three Jellyfin ports. The Jellyfin networking page lists 8096/tcp as the default HTTP port and 7359/udp as client discovery on the local network. It lists 8920/tcp as the HTTPS port and says Jellyfin does not use it until you enable HTTPS in the Networking settings.

`JELLYFIN_PublishedServerUrl` in `stack.env` sets the server URL that Jellyfin publishes in its discovery response. The Jellyfin configuration page says that without it, Jellyfin uses a URL based on its primary IP address. The example file leaves the variable commented out. Set it only to a real address.

If you put Jellyfin behind a reverse proxy, add the proxy's IP address under Known Proxies in the Networking settings of the admin dashboard. The Jellyfin documentation says Jellyfin discards forwarded-for headers that do not come from a known proxy, and that its remote access controls work through a reverse proxy only when the known proxies are set correctly. See the [Jellyfin networking page](https://jellyfin.org/docs/general/post-install/networking/). To find the NPM address on `media-net`, run `docker network inspect media-net` while NPM runs.

The compose file also gives Jellyfin a retry setting for locked databases. [lessons.md](lessons.md) explains it.

## qBittorrent

qBittorrent runs inside gluetun's network namespace. It has no address of its own, and gluetun publishes its WebUI. Open `http://your-server-ip:8080`.

1. Read the temporary password for the user `admin` with `docker logs qbittorrent`. The LinuxServer documentation says the image prints a temporary password on startup, and a new one on every start until you change it.
2. Set your own password on the WebUI tab of the Options dialog.
3. On the Downloads tab, set Default Save Path to `/data/downloads/complete`. Tick Use another path for incomplete torrents and set it to `/data/downloads/incomplete`.

Other containers must use the host name `gluetun` and port `8080` to reach qBittorrent, not `qbittorrent`. The name `qbittorrent` has no address on `media-net`. `docker network inspect media-net` lists gluetun and does not list qbittorrent.

## Prowlarr and FlareSolverr

Open `http://your-server-ip:9696`.

1. Add the indexers you have access to. This stack provides none.
2. Open the Apps settings and add Sonarr and Radarr. For Sonarr, set the Prowlarr server to `http://prowlarr:9696` and the Sonarr server to `http://sonarr:8989`. For Radarr, use `http://radarr:7878` as the application server. Paste each app's API key, which the app shows under Settings, General, Security. The Servarr wiki describes both server fields as URLs that include the protocol and the port.

Prowlarr does not run behind the VPN. Its requests, and those of FlareSolverr, leave through the host's own connection.

FlareSolverr solves Cloudflare challenges for indexers that need it. Prowlarr reaches it at `http://flaresolverr:8191`. The compose file does not publish port 8191, because only Prowlarr needs it. To use it, add an indexer proxy in Prowlarr, as the Servarr wiki describes.

1. Open the indexer proxy settings in Prowlarr and add a FlareSolverr proxy.
2. Enter a name and a tag, for example `flaresolverr`.
3. Set Host to `http://flaresolverr:8191`. The wiki says the host is the full path including the protocol and the port. Test, then save.
4. Add the same tag to each indexer that needs the proxy. The Servarr wiki says a proxy applies to the indexers that share its tag, and that a proxy without a tag is disabled.

The Servarr wiki says Prowlarr and FlareSolverr must use the same IP address for FlareSolverr to return valid cookies, including when either uses a proxy or VPN. They do in this compose file, because neither runs behind gluetun. If you move Prowlarr behind gluetun, move FlareSolverr with it.

The FlareSolverr README says each request launches a new browser, and that browsers use a lot of memory. Memory use therefore rises with concurrent requests, and the compose file sets no memory limit. Check that it answers from inside the container:

```bash
docker exec flaresolverr curl -sf http://localhost:8191/health
```

## Sonarr and Radarr

Sonarr is at `http://your-server-ip:8989` and Radarr at `http://your-server-ip:7878`.

1. Add a root folder in the Media Management settings. Use `/data/tv` in Sonarr and `/data/movies` in Radarr.
2. Add qBittorrent as a download client in the Download Clients settings. Set Host to `gluetun` and Port to `8080`, and enter the qBittorrent credentials you set.
3. Configure quality profiles by hand, or with [Recyclarr](recyclarr.md).

## Seerr

The `jellyseerr` service runs the Seerr image. It keeps the service and container name `jellyseerr`, so use that name on `media-net`. Open `http://your-server-ip:5055`.

1. In the media server settings, connect it to Jellyfin. Set the Internal URL to `http://jellyfin:8096` and sign in with your Jellyfin admin account. The Seerr documentation says the internal URL must be reachable from the Seerr container, and that `localhost` does not work for a container on a bridged network.
2. In the services settings, add Sonarr and Radarr. Seerr asks for a host name, a port and an API key, not a URL. Use host name `sonarr`, port `8989` and the Sonarr key, then host name `radarr`, port `7878` and the Radarr key. Leave Use SSL off.
3. In the Users settings, set the default request permissions for your users.

## Bazarr

Bazarr downloads subtitles for the series and movies that Sonarr and Radarr track. It mounts the media volume at `/data`, like Sonarr and Radarr, so the paths they report match and Bazarr needs no path mapping. Open `http://your-server-ip:6767`.

1. In the Library settings, open the Sonarr section, enable it, set Address to `sonarr` and Port to `8989`, paste the Sonarr API key, and use the Test Connection button. The Bazarr documentation says Docker users must give the container name, not `localhost`.
2. In the same Library settings, do the same in the Radarr section with `radarr`, port `7878` and the Radarr API key.
3. In the Languages settings, choose your languages and create a language profile on the Profiles tab. The same page has default profile settings for newly added series and movies.
4. In the Providers settings, enable the subtitle providers you have accounts for.

Bazarr keeps the API keys and the provider logins in its own settings under `${APPDATA_DIR}/bazarr`. Do not put them in `stack.env`.

## Next

- [nginx-proxy-manager.md](nginx-proxy-manager.md) to publish Jellyfin and Seerr under your own domain.
- [recyclarr.md](recyclarr.md), [cleanuparr.md](cleanuparr.md) and [tdarr.md](tdarr.md) for the library maintenance tools.
- [monitoring.md](monitoring.md) for metrics.
