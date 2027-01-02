# Recast

Recast schedules, records and replays live web streams on your own network. You give it a URL and a time window. A recorder machine opens the page in Chrome or Chromium, makes the player fullscreen, and captures the screen and audio with FFmpeg. You can watch while it records, and play back or download an MP4 afterwards.

## Applications

| Directory | What it is | Runs on |
| --- | --- | --- |
| [`recast-server`](recast-server/README.md) | Web UI, scheduler and job database (Flask, SQLite) | Linux, port 5000 |
| [`recast-recorder-linux`](recast-recorder-linux/README.md) | Recorder that captures a virtual display (Python) | Debian/Ubuntu, port 5001 |
| [`recast-recorder-windows`](recast-recorder-windows/README.md) | Recorder that captures the logged-on desktop (C#, WPF) | Windows 10/11, port 5001 |

You need one server and at least one recorder. Both recorders use the same server API, so you can mix them.

## How it works

```text
             schedule, play back                  live view, control page
  Browser ------------------------> Server   Browser ---------------------> Recorder
                                      ^                                        |
                                      |   register, heartbeat, poll for jobs   |
                                      +----------------------------------------+
                                      |                                        ^
                                      +----------------------------------------+
                                        fetch recordings, delete, live status
```

1. You schedule a job on the server. It adds 2 minutes before the start for browser setup and 1 minute after the end.
2. Recorders poll the server. When a job is due, the first recorder to ask gets it. You cannot assign a job to a particular recorder.
3. The recorder opens the URL with the chosen browser controller (`videojs`, `youtube` or `generic`) and records to HLS, which is also the live stream.
4. When the job ends, the recorder converts the HLS segments to MP4 and reports the file to the server.
5. The MP4 stays on the recorder. The server proxies playback and downloads, so **the recorder must be online to play its recordings**.

## Getting started

1. Install the server: see [recast-server](recast-server/README.md#install).
2. Install a recorder, and give it the server's address: see [Linux](recast-recorder-linux/README.md#install) or [Windows](recast-recorder-windows/README.md#install).
3. Open `http://<server>:5000/admin` and check that the recorder is listed.
4. Go to `http://<server>:5000/schedule` and schedule a recording.

## Network and security

| Port | Host | Used by |
| --- | --- | --- |
| 5000/tcp | Server | Browsers and recorders |
| 5001/tcp | Recorder | The server, and browsers for live view and the control page |
| 5900-5999/tcp | Recorder | VNC clients |

**Run Recast only on a trusted network.** The server and recorders have no login, and use plain HTTP by default. Anyone who can reach them can schedule or delete recordings and change recorder settings. The Linux recorder's VNC server has no password.
