# Recast Windows Recorder

Records scheduled streams on a Windows machine. It opens Chrome on the logged-on desktop, captures the screen and audio with FFmpeg, and serves the live stream and finished MP4s on port 5001.

For how the applications fit together, see the [top-level README](../README.md).

**Use a dedicated machine.** The recorder captures the whole desktop, so anything on the screen is recorded. Someone must be logged on for it to run.

## Requirements

- Windows 10 or 11
- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)
- Google Chrome
- [FFmpeg](https://ffmpeg.org/download.html), on `PATH` or set with `FfmpegPath`
- [VB-Audio Virtual Cable](https://vb-audio.com/Cable/), to record audio. Set Windows or Chrome to play through `CABLE Input`
- [TightVNC Server](https://www.tightvnc.com/download.php), optional, for remote control. Set a password in TightVNC
- An NVIDIA GPU for the default settings. Without one, set `HwAccel` to `none` and `VideoEncoder` to `libx264`

## Install

In PowerShell **as Administrator**, from this directory:

```powershell
.\setup_recorder.ps1
```

The script asks for the server URL, and for this recorder's hostname, ID and VNC port. Give each recorder a unique ID. It then builds the app, installs it in `C:\Program Files\Recast\WindowsRecorder`, opens ports 5001 and 5900-5999 in Windows Firewall, and creates shortcuts.

| Option | Effect |
| --- | --- |
| `-InstallPath <path>` | Install somewhere else |
| `-SkipBuild` | Use the existing `publish` folder |
| `-SkipFirewall` | Do not change firewall rules |
| `-SkipScheduledTask` | Do not create or change the logon task |

To update, run the script again. It keeps your settings, adds new ones, and warns you before it interrupts a recording.

## Starting automatically at logon (optional)

`setup_recorder.ps1` can install a scheduled task named `RecastWindowsRecorder`. It opens the recorder when you log on to Windows. It does not schedule recordings, and after a reboot the recorder stays offline until you log on. Use `-SkipScheduledTask` to leave the task out.

Do not run the recorder as a Windows service (for example, with NSSM). Services run outside your desktop session, so they cannot capture the screen or show Chrome on it.

## Run for development

Set `ManagementServerUrl`, `RecorderId` and `RecorderHostname` in `appsettings.json`, then:

```powershell
dotnet run -c Release
```

The recorder takes real jobs from that server. Close the installed recorder first, because both use port 5001.

## Control page

Open `http://<recorder>:5001/control`, or select **Open Control** in the app window, to:

- Start and stop VNC.
- Open Chrome in `manual` mode, for example to log in to a site, or in `automated` mode to start playback and fullscreen.
- Make a test recording.
- Change settings.

Each controller (`youtube`, `videojs`, `generic`) has its own Chrome profile in `%LOCALAPPDATA%\recast\.recast-chrome`, so sign in using the controller that you will record with.

## Recording

- A watchdog reloads the page if playback stalls during an automated session.
- HLS segments are saved in `hls\job_<job_id>`. MP4s are named `recast_job_<job_id>.mp4`.
- If the recorder restarts during a job, it continues the recording. If the job's end time has passed, it creates an MP4 from the saved segments.
- This recorder does not create playback thumbnails. The Linux recorder does.

## Configuration

Settings are in the `Recorder` section of `appsettings.json`, beside the executable. You can change most of them on the control page. Restart the recorder after you edit the file, because some settings are read only at startup.

| Key | Meaning |
| --- | --- |
| `ManagementServerUrl`, `RecorderId`, `RecorderHostname` | Server address and this recorder's identity |
| `FfmpegPath` | FFmpeg executable |
| `AudioDevice` | DirectShow audio device. If it is empty, there is no audio |
| `AudioApi` | Must be `dshow` or empty. Any other value disables audio |
| `CaptureMethod` | `gdigrab`, or `ddagrab` for Desktop Duplication |
| `DdagrabOutputIdx` | Monitor to capture with `ddagrab` (0 is the first) |
| `Width`, `Height`, `Framerate` | Output size and frame rate. With `ddagrab` and NVENC, the output is the monitor's own resolution |
| `HwAccel` | `nvenc`, `qsv`, `amf` or `none`. With `none`, `VideoEncoder` is used |
| `VideoBitrateK`, `VideoMaxrateK`, `VideoBufsizeK` | Bitrate settings in kbit/s |
| `OutputDirectory` | Where MP4s are saved. Relative paths start at the executable's folder |
| `RecorderLogLevel`, `FfmpegLogLevel` | Log detail |

Some settings do not do what you might expect:

- `PollInterval` and `HeartbeatInterval` are not used. The recorder contacts the server about every 5 seconds.
- TightVNC's port in the registry overrides the `VNC_PORT` environment variable, which overrides `VncPort`.
- `HwAccel` values `qsv` and `amf` currently record with libx264, because only NVENC encoding is implemented.

### Automatic recovery

| Key | Meaning |
| --- | --- |
| `AvSyncDetectionEnabled`, `AvSyncLiveCorrectionEnabled`, `AvSyncFinalizeCorrectionEnabled` | Detect audio drift, and correct it while recording or when creating the MP4 |
| `ChoppyStreamDetectionEnabled`, `ChoppyStreamThresholdPerSecond` | Detect dropped and duplicated frames |
| `ChoppyStreamCorrectionAction` | `nothing`, `restart_ffmpeg`, `restart_gpu` (NVIDIA only) or `reboot` |
| `DdaProbeEnabled`, `DdaProbeIntervalSeconds` | Test `ddagrab` capture while idle |
| `DdaProbeRestartOnFail` | Reboot if that test fails, or if any scheduled recording cannot start |

**`reboot` and `DdaProbeRestartOnFail` force Windows to restart after 3 seconds, without saving open work.** The recorder stays offline until someone logs on, unless Windows logs on automatically.

## Endpoints

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/status` | `RECORDING` if any browser session is open, otherwise `IDLE` |
| GET | `/control` | Control page |
| GET | `/live?job_id=<id>` | Live player |
| GET | `/hls/job_<id>/stream.m3u8` | Live HLS playlist |
| GET | `/recordings/<filename>` | Finished MP4s |
| POST | `/api/recordings/<filename>/delete` | Delete an MP4 |
| GET | `/api/live_ready` | Live stream state |
| GET | `/api/live_clients` | Always empty. Viewers are not tracked |
| GET, POST | `/api/config` | Read or change settings |
| GET | `/api/vnc/status` | VNC and controller state |
| POST | `/api/vnc/start`, `/api/vnc/stop` | Start or stop TightVNC |
| POST | `/api/session/launch` | Open Chrome |
| POST | `/api/session/stop` | Close Chrome, stop recording and create the MP4: `{"controller": "youtube"}` |
| GET | `/api/test_recording/status` | Test recording state |
| POST | `/api/test_recording/start`, `/api/test_recording/stop` | Start or stop a test recording |

Example body for `/api/session/launch`:

```json
{"controller": "youtube", "url": "https://www.youtube.com", "mode": "manual"}
```

## Troubleshooting

Logs are in the `logs` folder beside the executable:

| File | Contents |
| --- | --- |
| `recorder-<date>.log` | Application log. The latest 7 are kept |
| `ffmpeg-job-<id>-<time>.log` | Capture |
| `ffmpeg-finalize-job-<id>-<time>.log` | MP4 creation |

- **No audio:** check that `AudioDevice` matches a name listed by `ffmpeg -list_devices true -f dshow -i dummy`.
- **The web server does not start:** check whether another program is using port 5001.
