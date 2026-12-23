# Security

This stack runs services that download files, handle credentials and may face the internet. Read this page before you expose anything.

## What the compose file publishes

Every published port binds on all host interfaces, because the compose file gives no bind address.

| Port | Service | Notes |
| --- | --- | --- |
| 8080/tcp | qBittorrent WebUI, published by gluetun | The only port gluetun publishes |
| 9696 | Prowlarr | |
| 7878 | Radarr | |
| 8989 | Sonarr | |
| 6767 | Bazarr | |
| 5055 | Seerr | Candidate for the reverse proxy |
| 8096, 8920, 7359/udp | Jellyfin | 8096 is a candidate for the reverse proxy |
| 8265, 8266 | Tdarr | Controls file rewrites. Keep it on your network |
| 7982 | Recyclarr | Plain HTTP |
| 11011 | Cleanuparr | |
| 80, 81, 443 | Nginx Proxy Manager | Only with the NPM file. 81 is the admin UI |

These services publish nothing. FlareSolverr has port 8191 inside `media-net` only. The three Exportarr containers and the qBittorrent exporter publish no port. Recyclarr's management port 7983 is not published.

The only ports worth forwarding from your router are 80 and 443 to Nginx Proxy Manager. Do not forward the others. To reach the rest from outside your home, use a VPN into your network.

### Docker bypasses host firewalls such as UFW

When Docker publishes a port, the traffic is diverted before it reaches the chains that UFW uses, so a UFW rule does not block it. The Docker documentation on [packet filtering and firewalls](https://docs.docker.com/engine/network/packet-filtering-firewalls/) says this applies to Docker on Linux. Two ways to limit a port:

- Bind it to one address in the compose file, for example `"192.0.2.10:8096:8096"` instead of `"8096:8096"`. Use your host's LAN address. The Docker [port publishing page](https://docs.docker.com/engine/network/port-publishing/) shows how to publish a port on one host IP address, including the loopback address.
- Filter in the `DOCKER-USER` chain. The Docker [iptables page](https://docs.docker.com/engine/network/firewall-iptables/) describes it as a place for user-defined rules that run before Docker's own rules.

Test from another machine after any change. A scan of the host from the LAN or the internet shows what is open.

## What the VPN covers

Only qBittorrent uses the VPN. It runs in gluetun's network namespace through `network_mode: service:gluetun` and has no network interface of its own. Gluetun's firewall is documented in the [gluetun wiki](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/firewall.md). The compose file makes qBittorrent wait until gluetun reports healthy.

Prowlarr, FlareSolverr, Sonarr, Radarr and the other services are on `media-net` and leave through the host's own connection. Indexer lookups from Prowlarr use your real address.

Check the address qBittorrent uses. It must differ from your home address:

```bash
docker exec qbittorrent curl -s https://ifconfig.me/ip
```

Check once what happens when gluetun stops. Stop gluetun and check that qBittorrent no longer reaches the internet. Then start gluetun and restart qBittorrent so it rejoins gluetun's network:

```bash
docker stop gluetun
docker exec qbittorrent curl -s --max-time 10 https://ifconfig.me/ip || echo "no connection"
docker start gluetun
docker restart qbittorrent
```

In a test with two containers that shared one network namespace, stopping the first left the second with only a loopback interface, and starting the first again did not restore the second. This check covers that case. It does not test gluetun's own firewall or a VPN tunnel that drops while gluetun runs. If the container shows your real address while gluetun is stopped, do not use the stack until you find out why.

## Credentials in stack.env

`stack.env` holds your VPN credentials and API keys. `.gitignore` excludes it, and `scripts/validate.sh` fails when git tracks a file of that name. Keep the file readable by your own user only:

```bash
chmod 600 stack.env
```

Eleven services declare `env_file: stack.env`, so each one receives every variable in it, including the VPN credentials. These are gluetun, qbittorrent, prowlarr, radarr, sonarr, bazarr, recyclarr, jellyseerr, jellyfin, tdarr and qbittorrent-exporter. FlareSolverr, Cleanuparr and the three Exportarr containers have no `env_file`. The FlareSolverr README says it opens a browser to the URLs it receives, which is why the compose file keeps your credentials out of that container.

To count the `OPENVPN_` variables each running container holds, without printing a value:

```bash
for c in $(docker compose --env-file stack.env -f media-stack-gluetun.yml ps --format '{{.Name}}'); do
  printf '%s %s\n' "$c" "$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$c" | grep -c '^OPENVPN_')"
done
```

If that exposure bothers you, edit the compose file so that only gluetun reads the VPN variables, and keep the rest in a second file for the others.

The API keys of Sonarr and Radarr also live in `stack.env` for Recyclarr. Cleanuparr and Bazarr keep their copies in their own settings, and the Exportarr containers read the keys from `config.xml` through a read-only mount.

## Sign-in and passwords

- qBittorrent prints a temporary password for `admin` in its log until you set one. Set one.
- Tdarr has `auth=true` in the compose file. Keep it. See [tdarr.md](tdarr.md).
- Recyclarr needs a password of 12 to 128 characters in a secret file, and it speaks plain HTTP. See [recyclarr.md](recyclarr.md).
- Nginx Proxy Manager has an admin interface on port 81. Do not forward that port.
- Turn on authentication in each app's own settings, for Sonarr, Radarr, Prowlarr and Bazarr, and use a different password for each service.
- Leave the Cleanuparr setting that disables authentication for local addresses off.

## Containers and images

- Jellyfin runs as root, because the compose file sets no `user:` line and the image has no default user. The file's comment gives the reason for leaving it that way. A container user of 1000:1000 cannot write a config directory that another user owns, and SQLite then reports a read-only database.
- Gluetun has `NET_ADMIN` and the `/dev/net/tun` device, which the gluetun documentation uses in its Docker examples. No other service has added capabilities.
- Eight images use the `latest` tag, so an update can change what runs without a file edit. `scripts/validate.sh` lists them. The other images are pinned to a version. [operations.md](operations.md) describes how to update both kinds.

## TLS and public hosts

If you publish Jellyfin or Seerr through Nginx Proxy Manager, turn on Force SSL and HSTS for each host, as [nginx-proxy-manager.md](nginx-proxy-manager.md) shows. Do not publish the admin interfaces of the other services.
