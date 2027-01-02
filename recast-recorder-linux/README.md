# Recast Linux Recorder

Records scheduled streams on a Linux machine, with no monitor or desktop session needed. It runs Chromium on a virtual display, captures it with FFmpeg, and serves the live stream and finished MP4s on port 5001.

For how the applications fit together, see the [top-level README](../README.md).

## Install

You need a Debian or Ubuntu machine, a user with `sudo`, and a running [Recast server](../recast-server/README.md). From this directory:

```bash
./setup_recorder.sh
sudo systemctl start recast-recorder
```

The script asks for the server's hostname and IP address, and for this recorder's hostname and ID. Give each recorder a unique ID. The script then:

- Installs FFmpeg, Chromium, Xorg's dummy driver, Xvfb, x11vnc and PipeWire.
- Creates a `recast` user and installs the app in `/opt/recast`.
- Adds the server to `/etc/hosts` if it is not already there.
- Writes `/etc/X11/xorg.conf.d/10-dummy.conf` and allows any user to start Xorg. **Do not run it on a machine that you use as a desktop**, because this changes the system's Xorg configuration.
- Opens ports 5001 and 5900-5999 if `ufw` is installed.
- Enables the `recast-recorder` service at boot.

The recorder exits if it cannot register with the server. The service tries again every 10 seconds.

### Update

```bash
sudo ./deploy.sh
```

This stops the service, copies the code to `/opt/recast`, and starts the service again, **which interrupts any recording in progress**. It does not install Python packages. If `requirements.txt` changed, run `setup_recorder.sh` instead, then restart the service.

## Configuration

The recorder reads `/opt/recast/config.toml` if it exists, otherwise `config.toml` beside `config.py`. Change settings on the control page, or edit the file and restart the service. Saving from the control page rewrites the file without its comments.

See [`config.toml.example`](config.toml.example) for the available settings. The main ones are:

| Section | Key | Meaning |
| --- | --- | --- |
| `recorder` | `id`, `hostname` | This recorder's identity |
| `recorder` | `management_server_url` | Server address, such as `http://kate:5000` |
| `recorder` | `poll_interval`, `heartbeat_interval` | Seconds between polls and heartbeats |
| `recording` | `screen_width`, `screen_height`, `framerate` | Capture size and rate. The dummy display supports 1920x1080 and 1080x1920 |
| `recording` | `audio_source_name` | Used only if no audio source is detected |
| `video` | `hw_accel` | `none` (libx264), `nvenc`, `vaapi` or `qsv`. Recording fails if the chosen encoder is unavailable |
| `video` | `crf`, `maxrate_kbps`, `bufsize_kbps` | Quality and bitrate |
| `paths` | `output_dir` | Where MP4s are saved |
| `paths` | `chrome_profiles_dir` | Browser profiles, one per controller |

`input_framerate` and `output_framerate` appear in the example file and on the control page, but currently have no effect because the config loader drops them.

## Control page

Open `http://<recorder>:5001/control` to:

- Start a browser with VNC, for example to log in to a site. This always uses the `videojs` profile, so other controllers do not share the login. To log in for another controller, send `{"controller": "youtube", "url": "https://www.youtube.com", "mode": "manual"}` to `/api/session/launch`, then send `{"controller": "youtube"}` to `/api/session/stop` when you finish.
- Run a browser controller against a URL.
- Make a test recording.
- Change settings.

When a scheduled job starts, it closes the browser session and stops any test recording.

To watch a job over VNC, connect to port 5900. The control page shows the port for other sessions. VNC has no password.

## Recording

- Jobs use a 60 Hz Xorg dummy display. If it cannot start, they use Xvfb.
- MP4s are named `recording_<job_id>_<timestamp>.mp4`. Thumbnails are saved beside them, one for every 10 seconds of video.
- If the recorder restarts during a job, it starts the job again for its full length, not only the time that was left.
- Deleting a recording removes the MP4 but leaves its `.vtt` file and `.thumbs` folder.

## Browser controllers

Controllers are Python scripts that start playback and fullscreen for a type of site. See [browser_controllers](browser_controllers/README.md) to add one.

To test a controller without the server, run this from the installed copy:

```bash
cd /opt/recast
sudo -u recast venv/bin/python3 test_browser_controller.py <url> youtube --vnc
```

It also accepts `--width`, `--height` and `--duration` (in seconds, default 30). Do not run it during a recording: the `videojs` controller stops other Chrome processes before it starts.

## Endpoints

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/status` | Recorder status and current job |
| GET | `/live` | Live player |
| GET | `/live_hls/stream.m3u8` | Live HLS playlist |
| GET | `/control` | Control page |
| GET | `/recordings/<filename>` | Finished MP4s and thumbnails |
| POST | `/api/recordings/<filename>/delete` | Delete an MP4 |
| GET | `/api/live_ready`, `/api/live_clients` | Live stream state and viewers |
| GET, POST | `/api/config` | Read or change settings |
| GET | `/api/browser_session/status` | Browser session state |
| POST | `/api/browser_session/start_vnc`, `/api/browser_session/stop_vnc` | Start or stop VNC |
| POST | `/api/controller/run`, `/api/controller/stop` | Run or stop a controller |
| GET | `/api/test_recording/status` | Test recording state |
| POST | `/api/test_recording/start`, `/api/test_recording/stop` | Start or stop a test recording |
| GET | `/api/vnc/status` | VNC state for each controller |
| POST | `/api/vnc/start`, `/api/vnc/stop` | Start or stop VNC for a controller |
| POST | `/api/session/launch`, `/api/session/stop` | Start or stop a controller session |

## Troubleshooting

Service log:

```bash
sudo journalctl -u recast-recorder -f
```

More logs are in `/opt/recast/recorder_temp`:

| File | Contents |
| --- | --- |
| `browser.log` | Browser controller output for the latest job |
| `ffmpeg.log` | FFmpeg capture output |
| `xorg_<display>.log` | Virtual display |
| `x11vnc_<display>.log` | VNC server |
