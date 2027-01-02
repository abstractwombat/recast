# Recast Server

The web UI, scheduler and job database for Recast. It hands jobs to recorders and proxies their recordings to your browser. It does not record or store video itself.

For how the applications fit together, see the [top-level README](../README.md).

## Install

On a Debian or Ubuntu machine, run as root from this directory:

```bash
sudo ./setup_server.sh
sudo systemctl start recast-server
```

The script creates a `recast` system user, installs the app and a Python virtual environment in `/opt/recast`, opens port 5000 if `ufw` is installed, and enables the `recast-server` service at boot.

Open `http://<server>:5000`. To view logs:

```bash
sudo journalctl -u recast-server -f
```

### Update

Run `setup_server.sh` again, then `sudo systemctl restart recast-server`. An existing `config.toml` is kept.

## Run for development

```bash
python3 -m venv venv
source venv/bin/activate          # Windows: venv\Scripts\activate
pip install -r requirements.txt
cp config.toml.example config.toml
# Edit [paths] in config.toml to point to writable locations
python recast_server.py
```

## Configuration

The server reads `/opt/recast/config.toml` if it exists, otherwise `config.toml` beside `config.py`. Restart the server after a change.

| Section | Key | Default | Meaning |
| --- | --- | --- | --- |
| `server` | `host` | `0.0.0.0` | Address to listen on |
| `server` | `port` | `5000` | Port to listen on |
| `server` | `debug` | `false` | Flask debug mode. Do not enable it on a shared network |
| `paths` | `database` | `/opt/recast/recordings.db` | SQLite file, created on first start |
| `paths` | `recordings_dir` | `/opt/recast/recordings` | Created at startup, but recordings stay on the recorders |

If you change the port, also update the firewall rule and each recorder's server URL. The Linux recorder's setup script always writes port 5000.

## Pages

| Path | Purpose |
| --- | --- |
| `/` | Live, upcoming and recorded streams |
| `/admin` | Recent jobs, active recorders and recordings, with buttons to finish, discard, cancel, rename and delete |
| `/schedule` | Schedule a recording |
| `/playback/<job_id>` | Play a recording |

## Job lifecycle

```text
PENDING -> ASSIGNED -> STARTING -> RECORDING -> STOPPING -> CONVERTING -> COMPLETED
```

Some states can be skipped: `STOPPING` appears mainly when you stop a job early, and the Linux recorder does not report `STARTING`. A job can also end as `FAILED` or `CANCELLED`.

- On the admin page, **Finish & Save** ends a recording early and keeps what was captured. **Discard** ends it and deletes what was captured. Jobs that have not started have a cancel button (✖) instead.
- Once a job is `STOPPING` or `CONVERTING`, it can no longer be discarded. Delete the recording when it is ready.
- A recorder that restarts gets its unfinished job back.
- A job fails if its recorder sends no heartbeat for 5 minutes, or sends heartbeats for 90 seconds without claiming the job. The 5-minute check runs when a page requests `/admin` or `/api/live_streams`.
- A recorder can ask for a failed job to be retried, which returns it to `PENDING`.

## API

All request bodies are JSON.

### Jobs and recordings

| Method | Path | Purpose |
| --- | --- | --- |
| POST | `/api/schedule_job` | Schedule a job |
| GET | `/api/jobs?status=<STATUS>` | List jobs. Without `status`, returns the latest 100 |
| GET | `/api/job_status/<job_id>` | Job details, with its recording if there is one |
| POST | `/api/jobs/<job_id>/title` | Rename a job: `{"title": "..."}` |
| POST | `/api/stop_job/<job_id>` | Finish early and save the recording. Returns 409 if the job is not active |
| POST | `/api/cancel_job/<job_id>` | Cancel a pending job, or discard an active recording. Returns 409 if the job is finishing or has ended |
| GET | `/api/live_streams` | Active streams and their live URLs |
| GET | `/api/browser_controllers` | Available browser controllers |
| GET | `/api/recordings` | List recordings |
| POST | `/api/recordings/<recording_id>/delete` | Delete from the recorder and the database |
| GET | `/api/recording_clients/<filename>` | Recent viewers of a recording |
| GET | `/recordings/<filename>` | Stream the MP4 (supports `Range`) |
| GET | `/download/<recording_id>` | Download the MP4 |
| GET | `/recording_assets/<filename>/vtt` | Thumbnail track |
| GET | `/recording_assets/<filename>/thumbs/<image>` | Thumbnail image |

For example, to schedule a job:

```bash
curl -X POST http://localhost:5000/api/schedule_job \
  -H 'Content-Type: application/json' \
  -d '{
    "url": "https://www.youtube.com/watch?v=VIDEO_ID",
    "title": "My stream",
    "start_time": "2030-01-01T18:00:00-07:00",
    "end_time": "2030-01-01T19:00:00-07:00",
    "browser_controller": "youtube"
  }'
```

Times without an offset are read in the server's time zone. `browser_controller` is `videojs`, `youtube` or `generic` (the default).

### Recorders

| Method | Path | Purpose |
| --- | --- | --- |
| POST | `/api/recorder/register` | Add or update a recorder |
| POST | `/api/recorder/heartbeat` | Report status and current job |
| POST | `/api/recorder/get_job` | Resume an unfinished job, or claim the next due one |
| POST | `/api/recorder/update_job_status` | Report job progress |
| POST | `/api/recorder/upload_recording` | Register a finished recording. Sends metadata only, not the file |

The server contacts recorders on port 5001 over HTTP. This is not configurable.
