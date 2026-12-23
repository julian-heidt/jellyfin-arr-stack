# Tdarr

Tdarr scans a library and rewrites files that match rules you choose. This stack uses it to remove audio and subtitle tracks you do not want, without re-encoding the video. Tdarr is optional. Skip this page if you do not want a tool that rewrites your files.

## What the compose file runs

- Image `ghcr.io/haveagitgat/tdarr:3.14.00`. One container holds the server and one internal node, set by `internalNode=true`. The [Tdarr Docker documentation](https://docs.tdarr.io/docs/installation/docker/run-compose) describes this layout.
- CPU only. The file maps no GPU device.
- The web UI on port 8265 and the server port on 8266, both published.
- Authentication on, through `auth=true`. The [Tdarr authentication page](https://docs.tdarr.io/docs/other/authentication) says authentication is on by default from version 3.00.00.
- The media volume at `/data`, the same layout Sonarr and Radarr use.
- No memory or CPU limit, so Tdarr workers can use as much of the host as they are allowed.

| Container path | Volume | Default location | Holds |
| --- | --- | --- | --- |
| `/app/server` | `tdarr_server` | NFS, `${APPDB_EXPORT}/tdarr/server` | Server data and database |
| `/app/configs` | `tdarr_configs` | NFS, `${APPDB_EXPORT}/tdarr/configs` | Server and node configuration |
| `/app/logs` | `tdarr_logs` | NFS, `${APPDB_EXPORT}/tdarr/logs` | Logs |
| `/temp` | `tdarr_cache` | `${APPDATA_DIR}/tdarr/cache` | Transcode cache |
| `/data` | `media_dir` | `${APPDATA_DIR}/media` | Media |

The first three volumes are NFS volumes, and they use `NAS_ADDR` and `APPDB_EXPORT` from `stack.env`. The reason is in [lessons.md](lessons.md). The Tdarr documentation says Tdarr stores credentials in its SQLite database, and [lessons.md](lessons.md) explains what SQLite on NFS costs.

## Choose where the database lives

### On a NAS

Create the directories on the NAS, below the export that `APPDB_EXPORT` names, and own them by the user that Tdarr runs as. The example uses 1000:1000.

```bash
sudo mkdir -p /mnt/appdata/appdb/tdarr/{server,configs,logs}
sudo chown -R 1000:1000 /mnt/appdata/appdb/tdarr
sudo chmod -R 775 /mnt/appdata/appdb/tdarr
```

Export that directory over NFS to the Docker host. The mount options in the compose file are `nfsvers=4.1,rw,hard,noatime`, so the server must offer NFS 4.1.

If the NAS runs ZFS, put the directory on its own dataset and set `sync=disabled` on that dataset only. [lessons.md](lessons.md) explains the trade-off, which includes losing the most recent writes after a crash. Back the database up.

### On local disk

Use `media-stack-no-nfs.override.yml`, as [install.md](install.md) shows. The override puts the three volumes under `${APPDATA_DIR}/tdarr/server`, `configs` and `logs`. Local disk avoids the network round trip that [lessons.md](lessons.md) describes.

## Start and sign in

```bash
docker compose --env-file stack.env -f media-stack-gluetun.yml up -d tdarr
```

Add `-f media-stack-no-nfs.override.yml` if you use it. Open `http://your-server-ip:8265` right after the first start and create the account. The Tdarr authentication page says that until an account exists, anyone who can reach the web UI can create the first account. The same page says that with `auth` set to `false`, anyone who can reach the web UI or the server port has full control of Tdarr. The compose file leaves `auth=true`.

Tdarr belongs on your local network. Do not forward ports 8265 or 8266 on your router and do not create an NPM host for it.

## Library setup

1. In the Tdarr UI, open Libraries and add a library.
2. Point the source at a test folder, as the next section describes. Do not use `/data/tv` or `/data/movies` yet.
3. Set the transcode cache to `/temp`. The Tdarr documentation says Tdarr transcodes into the cache folder and then copies the file back into the source library, replacing the original.
4. Click the name of your node in the Nodes section at the top of the Tdarr tab, and start one CPU transcode worker with the plus button. The Tdarr documentation says workers do not process items unless Process Library is on in the library settings and the current time is inside the library's schedule.
5. In the library's transcode options, choose Tdarr Plugins and add the plugins you want.

Each job writes a new file into the cache, so size the cache for your largest files multiplied by the number of workers you run.

## Example plugins

Tdarr loads community plugins from the [Tdarr_Plugins](https://github.com/HaveAGitGat/Tdarr_Plugins) repository. These two remove tracks and copy everything else. The source of both builds an `ffmpeg` command with `-c copy`, so they do not re-encode. Check the plugin IDs against the Plugins tab of your Tdarr version, because the repository changes. The plugin versions that this page describes are 1.4 for the audio plugin and 2.6 for the subtitle plugin.

### Keep native and English audio

`Tdarr_Plugin_henk_Keep_Native_Lang_Plus_Eng`, named "Remove All Langs Except Native And English".

- Set `radarr_url` to `http://radarr:7878` and `sonarr_url` to `http://sonarr:8989`, and fill in `radarr_api_key` and `sonarr_api_key`. Enter them in the Tdarr UI, not in a file in this repository.
- The plugin asks Radarr and Sonarr for the original language of each file, through the `/api/v3/parse` endpoint with the file name. It keeps audio in that language, in English and in `und`, and removes the other audio tracks.
- It keeps any audio track that has no language tag.
- Leave `priority` at its default, which asks Radarr first. A TV file gets no match from Radarr, and the plugin then asks Sonarr.
- Leave `user_langs` empty unless you want one more language kept everywhere. Leave `api_key`, the TMDB key, empty. The plugin's tooltip says it uses that key only with Sonarr, when Sonarr finds no match, returns no original language or returns English.
- If neither app knows the file, the plugin skips it. If removing tracks would leave no audio, the plugin cancels and leaves the file alone.

### Clean subtitles

`Tdarr_Plugin_MC93_Migz4CleanSubs`, named "Migz Clean Subtitle Streams".

- Set `language` to a list such as `eng,und`. The plugin removes every subtitle track whose language tag is not in the list, so list `und` to keep tracks with an undefined language.
- Leave `commentary` at `false`, `sdh` at `true` and `tag_language` empty. The plugin's tooltip says `sdh` applies only when `commentary` is also `true`, so with these values it keeps SDH tracks.
- It touches subtitle tracks only. It never changes audio.

## Test first

Run Tdarr against one folder and change nothing in your real libraries until you have checked the result.

1. Copy one show or movie that has several audio and subtitle tracks into a folder outside your libraries. Tdarr writes as `PUID` and `PGID`, so that user must be able to write the folder.

   ```bash
   sudo mkdir -p "${APPDATA_DIR:?}/media/tdarr-test"
   sudo chown -R "$USER" "${APPDATA_DIR:?}/media/tdarr-test"
   cp -a "$APPDATA_DIR/media/tv/<Show>" "$APPDATA_DIR/media/tdarr-test/"
   ```

   Tdarr sees the copy at `/data/tdarr-test/<Show>`. Sonarr and Radarr do not look there, and Jellyfin has no library for it. If your login user is not the user Tdarr runs as, make the folder writable for that user too.
2. Record the tracks and a checksum of the video stream before the run. This prints one line per stream with its index, type and language tag:

   ```bash
   ffprobe -v error -show_entries stream=index,codec_type:stream_tags=language -of csv=p=0 file.mkv
   ffmpeg -v error -i file.mkv -map 0:v:0 -c copy -f md5 -
   ```

3. Add one library that watches only the test folder. Turn off scheduled scans and folder watching for any other library.
4. Let the plugins run. The Tdarr 3.14.00 web UI has a Staging section on the Tdarr tab. A processed file waits there until you accept it with the actions button. The checkbox "Auto accept successful transcodes" at the top of the section moves new files into the library without that step, so leave it off for the test.
5. Run the same two commands on the result. Check that the audio you want is still there, that no file has zero audio tracks, that the subtitles match your list, and that the video checksum is unchanged. The checksum covers the video packets, which the plugins copy as they are.
6. Accept the result only after that. Then point a library at one real folder, such as a single series under `/data/tv`.

By default, accepting a job replaces the original file. The library also has an Output folder switch. With it on, accepted files go to the folder you name. Create that folder the same way as the test folder, and keep it outside the library's source folder, because the Tdarr UI warns that Tdarr might get stuck in a loop otherwise. The output settings include "Copy to output if conditions already met" and "Delete source file". Keep "Delete source file" off during the test.

Without an output folder, assume that you cannot undo an accepted job, and keep a backup of anything you cannot replace.
