# Nginx Proxy Manager

`nginx-proxy-manager.yml` runs Nginx Proxy Manager (NPM), which publishes Jellyfin and Seerr under your own domain with Let's Encrypt certificates. NPM is optional. The media stack works without it on your local network.

The file passes both `docker stack config` and `docker compose config`, so you can run it two ways.

- As a Swarm service with `docker stack deploy`.
- As a plain Compose project with `docker compose`. Use this on a single host without Swarm.

## What the file does

- Pins the image to `jc21/nginx-proxy-manager:2.17.1`.
- Publishes ports 80, 81 and 443 in host mode. Port 81 is the admin interface. The Docker documentation says `mode=host` publishes a port on the swarm node that runs the task and bypasses the routing mesh.
- Mounts `${APPDATA_DIR}/nginxproxymanager/data` at `/data` and `${APPDATA_DIR}/nginxproxymanager/letsencrypt` at `/etc/letsencrypt`. `APPDATA_DIR` defaults to `/mnt/docker`.
- Joins the external networks `media-net` and `proxy-net`. `media-net` lets NPM reach Jellyfin and Seerr by name. `proxy-net` is for other web applications you want NPM to proxy.
- Runs one replica. As a Swarm service, a placement constraint pins it to the node named in `NPM_NODE`.
- Sets `order: stop-first` for updates, so Swarm stops the old task before it starts the new one. Two tasks never use the same data directories at once. The cost is that NPM is down while one task stops and the next starts.
- Sets `failure_action: rollback` for updates, which tells Swarm to roll the service back when an update fails.
- Runs `/usr/bin/check-health` as its health check. The script ships in the NPM 2.17.1 image. It requests `http://127.0.0.1:81/api/` with `curl` (the script reads `NPM_ADMIN_PORT` and falls back to 81) and passes the response to `jq`. It exits 0 only when the status in the response is `OK`.

Plain Compose reads the same file but handles the `deploy` section differently. A test with Compose 5.0.2 showed this.

- It ignores `placement`, `update_config` and `rollback_config`. Nothing pins NPM to a node, and nothing rolls an update back.
- It maps `restart_policy` with `condition: any` to the Docker restart policy `always`. The `delay` and `window` values do not apply.
- It can print warnings that it ignores Swarm-only settings. The warnings are expected.

## Before you start

1. Create the networks, as described in [install.md](install.md). A Swarm service needs overlay networks. Plain Compose on one host works with bridge networks.
2. Create the data directories on the node that runs NPM:

   ```bash
   sudo mkdir -p "${APPDATA_DIR:-/mnt/docker}"/nginxproxymanager/{data,letsencrypt}
   ```

3. Forward ports 80 and 443 on your router to that node. Do not forward port 81.

## Run it as a Swarm service

`docker stack deploy` fills in `${VAR}` expressions from your shell. It does not read `stack.env`. The file's built-in fallback for `NPM_NODE` is a placeholder default; set your own. Use the host name that `docker node ls` shows for the node you want:

```bash
docker node ls
export NPM_NODE=your-node-name
docker stack deploy -c nginx-proxy-manager.yml npm
docker service ps npm_npm
```

The stack name is `npm`, so the service is `npm_npm`. Host-mode ports bind only on the node that runs the task, and your router forward points at that node. That is why the file pins the service. Change `NPM_NODE` if the forward points at another node. If you changed `APPDATA_DIR`, export it before `docker stack deploy` as well.

Render the file without deploying to check the values:

```bash
NPM_NODE=your-node-name docker stack config -c nginx-proxy-manager.yml
```

## Run it with plain Compose

Create `proxy-net` first if it does not exist yet, because the file declares it as an external network:

```bash
docker network inspect proxy-net >/dev/null 2>&1 || docker network create proxy-net
```

Give NPM its own project name with `-p npm`. Both compose files sit in one directory, so without `-p` they share a project name, and Compose then warns that it found orphan containers from the other file.

```bash
docker compose -p npm -f nginx-proxy-manager.yml up -d
```

`NPM_NODE` only matters to Swarm, because Compose has no nodes to choose between. Set `APPDATA_DIR` in your shell, or add `--env-file stack.env`, if you changed it from `/mnt/docker`.

## First sign-in

Open `http://your-server-ip:81`. NPM 2.17.1 shows a page titled "Welcome!" that asks you to create your admin account with a name, an email address and a password. The compose file sets no `INITIAL_ADMIN_EMAIL` or `INITIAL_ADMIN_PASSWORD`, and NPM creates a default admin only when both variables are set. NPM sends the email address of the signed-in user to Let's Encrypt. If NPM shows a sign-in page instead of the welcome page, the data directory already holds an admin account. The [NPM setup guide](https://nginxproxymanager.com/setup/) describes the first run.

## DNS and router

At your DNS provider, create an A record for each name that points to your public IP address.

```text
jellyfin.example.com   A   your-public-ip
requests.example.com   A   your-public-ip
```

Wait for the records to propagate before you request certificates.

## Proxy host for Jellyfin

In NPM, open the Proxy Hosts page and add a proxy host. The dialog has Details, Custom Locations, SSL and Advanced tabs in NPM 2.17.1.

1. Details tab.
   - Domain Names: `jellyfin.example.com`
   - Scheme: `http`
   - Forward Hostname / IP: `jellyfin`
   - Forward Port: `8096`
   - Turn on Websockets Support.
2. SSL tab.
   - In the SSL Certificate field, choose Request a new Certificate.
   - Turn on Force SSL, HTTP/2 Support and HSTS Enabled.
   - Complete the certificate dialog that opens. The NPM 2.17.1 dialog asks for a key type and has no email field. NPM passes certbot's `--agree-tos` flag for you.
3. Save.

The name `jellyfin` resolves because NPM and Jellyfin share `media-net`.

The Jellyfin nginx example sets two directives. Add them in the custom Nginx configuration field on the Advanced tab of the proxy host:

```nginx
proxy_buffering off;
client_max_body_size 20M;
```

The first turns off response buffering. The Jellyfin example comments it as a way to avoid a resource-heavy proxy while streaming. The second raises the request size limit. The Jellyfin example says the nginx default of 1M might not be enough for some posters. Then list NPM as a known proxy in Jellyfin, as [services.md](services.md) describes.

## Proxy host for Seerr

Repeat the steps with these values.

- Domain Names: `requests.example.com`
- Forward Hostname / IP: `jellyseerr`
- Forward Port: `5055`
- Websockets Support on.

The service keeps the name `jellyseerr`, so that is the host name to use.

## Keep the other services private

Do not create proxy hosts for Sonarr, Radarr, Prowlarr, qBittorrent, Bazarr, Tdarr, Recyclarr or Cleanuparr. Open them on your local network by port, and reach them from outside through a VPN into your network. See [security.md](security.md).

## Update NPM

Change the tag on the `image:` line and deploy again. Read the NPM release notes first.

Before you change the tag, check that the new image still ships the health check script. Run this from the repository root. It reads the tag from the file, so edit the file first:

```bash
docker run --rm --entrypoint sh "$(grep -oE 'jc21/nginx-proxy-manager:[^ ]+' nginx-proxy-manager.yml)" \
  -c 'command -v curl && command -v jq && test -x /usr/bin/check-health && echo ok'
```

The command must print `ok`. A new image without a working health check reports unhealthy.

To roll back by hand on Swarm, run `docker service rollback npm_npm`. With plain Compose, put the previous tag back and run `docker compose -p npm -f nginx-proxy-manager.yml up -d`.

## Check the proxy

```bash
docker service ps npm_npm                          # Swarm
docker compose -p npm -f nginx-proxy-manager.yml ps  # plain Compose
curl -I https://jellyfin.example.com
```

If certificate requests fail, confirm that ports 80 and 443 reach the node, that the A records point at your public address, and read the NPM log with `docker service logs npm_npm` or `docker logs <container>`.
