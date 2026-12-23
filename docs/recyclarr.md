# Recyclarr

Recyclarr copies quality profiles and custom formats from the [TRaSH Guides](https://trash-guides.info/) into Sonarr and Radarr. The stack runs it as a server that syncs once a day at midnight and serves a web UI. Recyclarr is optional.

## What the compose file runs

- Image `ghcr.io/recyclarr/recyclarr:9.2.0`, started as `user: "1000:1000"`. The Recyclarr documentation says the Docker image does not support `PUID` and `PGID`, so the owner of `${APPDATA_DIR}/recyclarr` must be that user.
- The web UI and the HTTP API on port 7982, published on all host interfaces. They speak plain HTTP.
- The management port 7983 is not published. It serves the health probe and metrics. The image's built-in health check reaches it inside the container, and nothing outside scrapes it.
- The config directory `${APPDATA_DIR}/recyclarr`, mounted at `/config`. Recyclarr also keeps the guide data it downloads there.
- The web UI user name from `RECYCLARR_AUTH_USERNAME`, which defaults to `notadmin`.
- The web UI password from a Compose secret, the file `${APPDATA_DIR}/recyclarr/recyclarr_password.txt`. The container reads it at `/run/secrets/recyclarr_password` through `RECYCLARR_AUTH_PASSWORD_FILE`.
- `stack.env` through `env_file`, so the container also receives `RECYCLARR_API_KEY`, `SONARR_API_KEY` and `RADARR_API_KEY`, and every other value in the file.

## Set it up

Do steps 1 and 2 before the first `up`. Do steps 3 to 7 after Sonarr and Radarr have started.

1. Set `RECYCLARR_API_KEY` in `stack.env`. Generate the key with `openssl rand -hex 32`. The server exits when its key has fewer than 32 characters. The placeholder in `stack.env.example` is shorter than that on purpose, so the server does not start until you set your own key.
2. Create the password file, as the next section shows. While the file is missing, `docker compose up` creates no containers.
3. Start the stack. The Sonarr and Radarr keys exist only after those apps have started, so keep the placeholders for the first `up`.
4. Copy the Sonarr and Radarr API keys into `SONARR_API_KEY` and `RADARR_API_KEY` in `stack.env`. Each app shows its key under Settings, General, Security.
5. Copy the template into the config directory:

   ```bash
   cp recyclarr/recyclarr.yml.example "$APPDATA_DIR/recyclarr/recyclarr.yml"
   ```

   The template reads both app keys with `!env_var`, so it holds no secret. The Recyclarr documentation says Recyclarr fails to load a config when an `!env_var` variable is missing or empty and has no default.
6. Recreate only this service, so that it receives the new keys:

   ```bash
   docker compose --env-file stack.env -f media-stack-gluetun.yml up -d recyclarr
   ```

   Add `-f media-stack-no-nfs.override.yml` if you use it. Naming the service keeps compose from touching the others. A later `up -d` for the whole stack recreates every service that reads `stack.env`, including gluetun and qBittorrent, because Compose recreates a service when the contents of its `env_file` change.
7. Wait until `docker compose --env-file stack.env -f media-stack-gluetun.yml ps` shows `recyclarr` as healthy. Preview what a sync would change, then run it:

   ```bash
   docker exec recyclarr recyclarr sync --preview
   docker exec recyclarr recyclarr sync
   ```

The `docker exec` commands use `RECYCLARR_API_KEY` from the container environment, not the web UI password. The Recyclarr documentation says the CLI inside the container reads the same variables as the server.

## The password file

The password must be 12 to 128 characters long. The server ignores trailing line breaks in the file and reads it only at start. These commands prompt without echoing, write the file without a trailing newline, and make it readable only by user 1000:

```bash
sudo install -m 600 -o 1000 -g 1000 /dev/null "$APPDATA_DIR/recyclarr/recyclarr_password.txt"
read -rsp 'Recyclarr web UI password: ' RPW; echo
printf '%s' "$RPW" | sudo tee "$APPDATA_DIR/recyclarr/recyclarr_password.txt" >/dev/null
unset RPW
```

Create the file before the first start, because Compose creates no containers while the file is missing. After you change the file, restart the container so the server reads it again:

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml restart recyclarr
```

A restart does not apply a new `RECYCLARR_AUTH_USERNAME`, because a container keeps the environment it was created with. After you change the user name in `stack.env`, run `docker compose --env-file stack.env -f media-stack-gluetun.yml up -d recyclarr`, which recreates the container.

If the password is shorter than 12 characters, the server does not start. Read `docker logs recyclarr` for the reason. In a test, the log said `Server startup failed: The sign-in password in RECYCLARR_AUTH_PASSWORD must be at least 12 characters`.

## Sign in to the web UI

Open `http://your-server-ip:7982/` and sign in with the user name and password above.

The [Recyclarr security documentation](https://recyclarr.dev/reference/server/security/) says the server speaks plain HTTP and does not mark its session cookie `Secure`, so the password and the cookie cross the network unencrypted. Use it only on a network you trust, or put a reverse proxy with TLS in front of it. The [web UI documentation](https://recyclarr.dev/reference/server/web-ui/) says the UI must sit at the root of its host name, so `example.com/recyclarr/` does not work. After 10 failed password sign-ins within one minute, the server refuses every password sign-in until the oldest failure is a minute old.

To publish the port only on the Docker host, change the `ports` entry of the `recyclarr` service to `"127.0.0.1:7982:7982"`. The `docker exec` commands need no published port.

## The template

`recyclarr/recyclarr.yml.example` uses these TRaSH Guides IDs. Each ID and name matches the TRaSH Guides repository.

| App | Item | Trash ID | Setting in the template |
| --- | --- | --- | --- |
| Sonarr | `[Anime] Remux-1080p` profile | `20e0fc959f1f1704bed501f23bdae76f` | Unmatched scores reset |
| Sonarr | `Anime Dual Audio` custom format | `418f50b10f1907201b6cfdf881f467b7` | Score 10 in that profile |
| Sonarr | `AV1` custom format | `15a05bc7c1a36e2b57fd628f8977e2fc` | Score 0 in that profile |
| Radarr | `HD Bluray + WEB` profile | `d1d67249d3890e49bc12e275d989a7e9` | Unmatched scores reset, quality definition `movie` |
| Radarr | `MULTi` custom format | `4b900e171accbfb172729b63323ea8ca` | Score -10000 in that profile |

It is an example. Replace the profiles with the ones you want. List the IDs that the downloaded guide data offers:

```bash
docker exec recyclarr recyclarr list quality-profiles sonarr
docker exec recyclarr recyclarr list custom-formats radarr
```

Two entries differ from the guide's own scores.

- The guide scores `AV1` at -10000 for the anime profile's score set. The template sets it to 0, so AV1 releases rank by their other scores. Delete the entry to keep the guide's penalty.
- The `MULTi` custom format matches release titles that carry a Multi tag. The template sets it to -10000 in the Radarr profile, which ranks those releases far below the others. Delete the entry if you want those releases.

The `Anime Dual Audio` score of 10 follows the TRaSH Guides anime page, which says a score of 10 prefers dual audio within the same tier. The page names 101 and 2000 for a stronger preference.

The TRaSH Guides profile `HD Bluray + WEB` sets its language to Original, and the guide recommends Original. The template adds no language custom format.

The template sets no `quality_definition` for Sonarr. Add one if you want Recyclarr to manage the size limits.
