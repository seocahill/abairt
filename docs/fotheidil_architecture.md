# Fotheidil Integration Architecture

## Overview

The Fotheidil integration processes voice recordings through ABAIR's transcription
service and imports the results as dictionary entries. It talks to the published
Abair API v4 (<https://api.abair.ie/v4/docs>) — the same `fotheidil-api` pipeline
that backs fotheidil.abair.ie, reached over HTTP rather than by driving the site
in a browser.

## Components

### `Fotheidil::ApiService`

Thin client for the API. Holds no state beyond the key:

| Method | Endpoint | Notes |
| --- | --- | --- |
| `submit(path, file_name:)` | `POST /subtitles` | Returns the integer job id |
| `status(id)` | `GET /subtitles/{id}` | Progress counters |
| `transcript(id)` | `GET /subtitles/{id}/transcript` | Segments, or `nil` while running |
| `key_status` | `GET /apikey/status` | Tier, quota, expiry |

Failures raise `Fotheidil::ApiService::Error` carrying the HTTP status and the
API's message.

### `Fotheidil::ProcessVideoOperation`

Trailblazer operation owning the pipeline:

1. `validate_voice_recording` — media must be attached
2. `lines_queued?` — a later check whose lines are already queued skips to
   `wait_for_entries` (only with `wait: false`)
3. `check_not_already_completed` — short-circuits finished recordings
4. `prepare_audio_track` — downsamples MP3 to 128kbps mono 16kHz
5. `determine_video_source` — reuses a given `fotheidil_video_id`, else the
   one the recording holds unless it completed, else submits; the id,
   `submitted_at` and `diarization_status: "processing"` are saved on the
   recording straight away
6. `wait_for_transcription` — waits until the transcript is available
7. `parse_segments` — drops segments missing timings or text
8. `save_segments`, `calculate_duration`, `check_segments` (logs a warning
   when segments look short), `create_entries` (then saves `lines_queued_at`)
9. `wait_for_entries` … `publish` — waits for every line, then completes

### Checking instead of sleeping (#294)

The jobs (`ProcessFotheidilVideoJob`, `TranscriptionRerunJob`) call their
operation with `wait: false`. Nothing sleeps: the transcript, and then the line
count, is checked once, and while it isn't ready the operation ends at
`End(:pending)` and the job enqueues itself again to check in 30 seconds. Each
check holds the shared `abair_api` concurrency slot for about a second.

- The transcript is waited for until an hour after `submitted_at` (a
  re-transcription: an hour after the run's `started_at`), then the run fails
  with "Timeout waiting for transcription to appear on Fotheidil". A timed-out
  or empty job is let go (`fotheidil_video_id` cleared), so the next retry
  submits the audio afresh.
- The lines are waited for until 30 minutes pass with no new line, counted
  from `lines_queued_at` or the latest line (`VoiceRecording#lines_deadline`),
  so a long recording whose lines keep arriving isn't timed out.
- A deploy that stops a check loses nothing: the next check, or
  `FotheidilFixerJob`'s retry, reuses the stored job id instead of uploading the
  audio again. The fixer leaves a recording alone while its checks are within
  those deadlines.

Without `wait:` (the console) the operation blocks until done, as before.

`Fotheidil::CreateSpeakerEntriesService` and `Fotheidil::SegmentUploadChecker`
are unchanged; they consume the segment shape described below.

## Segment shape

`GET /subtitles/{id}/transcript` returns:

```json
{
  "id": 3826,
  "status": "completed",
  "media_length": 3.24,
  "transcript": [
    {
      "id": "0000",
      "text": "Nuair a bhí na robáil ag imirt tamall ón teach.",
      "speaker": "SPEAKER_00",
      "startTimeSeconds": 0.57,
      "endTimeSeconds": 2.87,
      "checked": false
    }
  ]
}
```

The `transcript` array is stored verbatim in `voice_recording.segments`.

## Configuration

```yaml
# bin/rails credentials:edit
abair:
  api_key: <key from https://auth.abair.ie/api-keys>
```

`ENV["ABAIRT_API_KEY"]` is used as a fallback. Check a key with:

```ruby
Fotheidil::ApiService.new.key_status
# => {"tier" => "basic", "status" => "active", "tokens_left" => 499987, ...}
```

## API quirks worth knowing

- **Status lags the transcript.** Completed jobs can sit at
  `audio_extraction_progress: 99` with `status: "processing"` while the
  transcript is already available. `transcript` therefore treats a `409` as the
  only reliable "not ready" and never consults `status`.
- **Media names must be unique.** The API derives its stored name from
  `fileName` and rejects a repeat with `HTTP 500 {"message": "audio already
  uploaded"}`, so the operation appends a random suffix per submission.
- **Job ids are integers**, despite the spec documenting a UUID.
- **A missing `profiles` row breaks key creation.** Accounts created before
  ABAIR added the API-key feature have no row in their Supabase `profiles`
  table, which surfaces as `PGRST116` when accepting the usage agreement and
  `403 "No active Billing-Key found for this account"` on every API call.

## Watching it: the Processing filter (#295)

Admin → Recordings → **Processing** (`/admin/recordings?show=processing`) lists
every recording still on its way through abair.ie, newest first
(`RecordingPipeline.recordings`): a transcription or import that is pending,
running or failed, or media with no lines that never finished. Skipped imports
are left out. Each row shows its stage (Importing, Waiting to start,
Transcribing · N min since `submitted_at`, Making lines · lines of segments, or
Failed), the abair.ie job id, and `last_error` with `failed_at`.

- **Try again now**, on failed rows and rows waiting to start, queues
  `ProcessFotheidilVideoJob` with the stored job id, exactly as
  `FotheidilFixerJob` does, so nothing is resubmitted. Rows still transcribing
  or making lines have no button; a recording without media says "No media".
- Failed rows say when the fixer next runs (its Solid Queue recurring task);
  it retries one recording a run.
- The card above the table is `key_status`, kept for 10 minutes
  (`RecordingPipeline.abair_key`); when abair.ie can't be reached it says so
  and links to status.abair.ie.
- The pill and the admin inbox ("Processing problems") count failed
  recordings (`RecordingPipeline.failed`).

```ruby
RecordingPipeline.new.for(VoiceRecording.find(210))
# => #<data Row stage: :failed, detail: nil, job_id: "4468", error: "Abair API 503: …", failed_at: …>
```

## Debugging

```ruby
service = Fotheidil::ApiService.new
id = service.submit("/tmp/clip.mp3", file_name: "clip-#{SecureRandom.hex(4)}.mp3")
service.status(id)
service.transcript(id)
```

The whole pipeline is runnable from the console:

```ruby
Fotheidil::ProcessVideoOperation.call(voice_recording: VoiceRecording.find(210))
# reuse an existing job instead of re-submitting:
Fotheidil::ProcessVideoOperation.call(voice_recording: vr, fotheidil_video_id: "3826")
# one check, the way the job runs it:
Fotheidil::ProcessVideoOperation.call(voice_recording: vr, wait: false).terminus.to_h[:semantic]
# => :pending, :success, :failure or :already_completed
```
