# Roadmap

Maintained by the architect (see `ARCHITECT.md`). Owner edits welcome.

## Now (approved / building)

- New this week (lens 6, ranked):
  - #228 websocket-driver critical CVE and bundler-audit failing CI (tier 1 `auto`)
  - #229 access holes: restore, speaker edits, magic-link expiry (tier 3, waits for the owner's yes and A/B)
  - #230 consistent, verified backups with a monthly restore check (tier 1 `auto`; the owner runs `docker stack deploy` once after it merges)
  - #231 Sentry sampling and a real `/up` health check (tier 1 `auto`)
- #207 recordings filters under 1 s (`building` since 2026-11-24, no PR yet)
- #208 cached tag counts: built in #227, `needs-human` (only the production timing is unproven)
- #210 lighter pages on phones (`building`, no PR yet)
- #203 retire features (owner's own, approved, `building`)
- #121 simplify users: steps 1, 2 and 4 shipped; step 3 `blocked` on the owner's A/B answer
- #124 waveform peaks out of the recording row (approved, waiting on the owner's answer about the 79-minute test)
- Dependabot, waiting for the owner: #222 pagy 5 → 43 (major), #223 sentry and redis, #226 diff-lcs 2.0 (test-only, so it can merge on green)

## Next (proposed, awaiting decision)

Tier 3 waiting: #229 (1 of a maximum of 6). Owner-only actions:
1. Switch off Cloudflare Web Analytics on abairt.com (its beacon is in every page; this has been asked since 2026-11-23)
2. Optional Cloudflare Cache Rule for `assets.abairt.com` (from #188)
3. Flag rollouts: `f170_search_to_moment`, `f172_place_pages`, `f140_check_mode`, `f121_simple_signup`, `f171_mutation_search`, `f133_retranscribe`
4. Flag cleanup: say whether `f81_listening_controls`, `f82_moment_links`, `f125_early_play` and `f126_android_version` are on for everyone, and the cleanup issues follow

Shipped since last update:
- #133 re-transcribe safely, all steps (#214, #215, #217)
- #171 mutation-aware search (#202)
- #188 direct play and vendored JavaScript (#219)
- #181 Tailwind 4 (#216)
- #209 Ruby 3.4.13 (#212)
- status retired (#218)
- dotenv 3 and redis 6

## Later (ideas not yet worth a proposal)

- Browser hardening (lens 6, next): CSP is fully commented out, and so are `force_ssl`/`assume_ssl` (so there is no HSTS; checked live 2026-11-30), `config.hosts` and Permissions-Policy. Start with CSP in report-only mode.
- Speaker privacy (lens 6, needs the owner): `/users/:id` shows a speaker's "Location" (`address`) to anyone, and `/users` puts every speaker's `lat_lang` on a public map. There are no consent fields. The privacy notice (`docs/privacy.md`, 2023) says "no third-party services", but the app uses Sentry, OpenAI and Mailjet. Account deletion (`UsersController#destroy`) deletes nothing but says it did. See this week's digest question.
- MCP provenance (lens 8): `McpController` never sets PaperTrail `whodunnit`, so edits made through the MCP show as "system" (contradicting `docs/mcp.md:10`). The MCP `create_dictionary_entry` tool has no `authorize!`. `POST /oauth/register` has no rate limit.
- Pipeline resilience (lens 1): `ApplicationJob` has no retry policy; only 2 of 26 jobs set `retry_on` or `discard_on`. TTS, diarization, Fotheidil, geocoding and OpenAI calls have no HTTP timeouts, and `Api::TextToSpeechController` calls TTS inside the request.
- Unpinned `yt-dlp` download in the `Dockerfile` (`releases/latest`), so builds aren't reproducible and there's a supply-chain risk. Pin a version and checksum it.
- Pipeline failure visibility: add a visible "transcription failed / retrying" state. `ServiceStatus` was retired in #218, so alerts on abair.ie outages need another source. (Lens 1.)
- Review throughput: 0 of 8,601 segments in the 20 newest recordings are checked. A fast review queue for unchecked segments, ordered by low ASR confidence once #75 exists. (Lens 3.)
- MCP/API payload size: `list_voice_recordings` (limit 20) returns ~2 MB because every segment is inlined. Return summaries plus a link to segments. (Lens 8.)
- Long-file handling from `TODO.md`: split uploads over ~10 minutes and set an upload size limit. (Lens 3/5.)
- R2 public bucket and Cloudflare CDN for audio, from `TODO.md` "Asset caching": media already plays from `assets.abairt.com`; only the owner's Cache Rule is left (#188). (Lens 5.)
- Upgrade wavesurfer.js 6.2 → current major (v7 rewrite: native regions/peaks API). After #80, so the peaks work carries over. (Lens 2/5.)
- Recording page: `@recording.users.each` runs a `COUNT` per speaker (N+1) in `show.html.erb`; the page is 70–100 ms today, so it's low priority. (Lens 5.)
- `PlacePins` and `recording_pins` run on every recordings-list view (~30 ms); cache them like #208 once #207 lands. (Lens 5.)
- Long recordings without stored peaks (e.g. #200, 79 min) still decode the full file for the waveform; #124 covers it after the owner's test. (Lens 5.)
- Ga/En subtitle toggles only render on the index (`controller.action_name == "index"`); the show page has no way to hide English while listening. Fold into #81 if approved. (Lens 2.)
- Open PRs from the owner, still undecided: #70 (retire learning features, new home page), #57 (radio mode), #49 (speech AI plan).

## Lens log

| Week of | Lens | Proposals |
|---|---|---|
| 2026-11-07 | 1. Transcription pipeline (plus week-one foundations) | #72 Flipper, #73 security scans (auto), #74 analytics, #75 ASR eval/WER |
| 2026-11-08 | 2. Listening experience and mobile UX | #80 fast-start playback (auto), #81 listening controls, #82 moment links + phone header |
| 2026-11-15 | 3. Contributor and editor workflows | #140 check mode, #141 full segment history (auto), #142 training-data progress |
| 2026-11-18 | 4. Search, dictionary and discovery | #169 search never errors (auto), #170 search to moment, #171 mutation-aware search, #172 place pages |
| 2026-11-23 | 5. Performance and media delivery (plus urgent security) | #207 recordings filters under 1 s (auto), #208 cached tag counts (auto), #209 Ruby 3.4.13 RCE fix (auto), #210 lighter pages on phones (auto) |
| 2026-11-30 | 6. Security, privacy and reliability | #228 websocket-driver CVE + CI gate (auto), #229 access holes (tier 3), #230 verified backups (auto), #231 Sentry sampling + health check (auto) |
