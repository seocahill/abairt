# Roadmap

Maintained by the architect (see `ARCHITECT.md`). Owner edits welcome.

## Now (approved / building)

- New this week (lens 7, ranked):
  - #258 every page: language, titles, skip link, named buttons, labelled fields, contrast, phone menu (tier 2, `f258_a11y_basics`)
  - #259 edit a line with a keyboard or on a phone; dictionary editing is broken today (tier 2, `f259_line_editing`)
  - #260 recording player: named controls, 44px targets, line announcements, Ga/En captions on videos (tier 2, `f260_accessible_player`)
  - #261 axe accessibility check in CI (tier 1 `auto`)
- #207 recordings filters and text search under 1 s (`building` since 2026-11-24, no PR; the watchdog measured text search at 7–24 s on 2026-12-05)
- #121 simplify users: steps 1, 2 and 4 shipped; step 3 `blocked` on the owner's A/B answer
- #250 restore check from the S3 copy (owner's backlog, unlabelled)
- #257 MCP `rerun_abair_asr` (owner's PR, open)

## Next (proposed, awaiting decision)

Tier 3 waiting: #229 (1 of a maximum of 6). `auto` unbuilt: #207, #121, #258–#261 (6, at the limit, so no new `auto` proposals next week unless urgent).

Owner-only actions:
1. #229: approve, and choose A or B for speaker edits
2. Switch off Cloudflare Web Analytics on abairt.com (its beacon is in every page; asked since 2026-11-23)
3. Optional Cloudflare Cache Rule for `assets.abairt.com` (from #188)
4. Flag rollouts: `f170_search_to_moment`, `f172_place_pages`, `f140_check_mode`, `f121_simple_signup`, `f171_mutation_search`, `f133_retranscribe`
5. Flag cleanup: say whether `f81_listening_controls`, `f82_moment_links`, `f125_early_play` and `f126_android_version` are on for everyone, and the cleanup issues follow

Shipped since last update:
- #228 websocket-driver 0.9.1 (#236) and CI fails on gem CVEs (#237)
- #230 verified snapshot backups (#238), primary only (#248); #245 corrupt index repaired by the owner on 2026-12-05
- #231 Sentry sampling and a real `/up` (#244)
- #208 cached tag counts (#227), #210 lighter phone pages (#234)
- #124 waveform peaks as a cached file (#247), #203 retire features (#253)
- Owner's MCP assistant work: `save_transcription` (#249), Assistant edits admin page (#252), play-with-context in check mode and assistant edits (#254, #255), `append_entry_note` (#256)
- pagy 43 (#242), diff-lcs 2.1 (#235), Sentry 7.3 and redis 6.1 (#233), minor/patch bumps (#239, #240)
- Not planned: Litestream (#243, #246), the owner kept the snapshot backups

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
- Dark mode (lens 7, needs the owner): there is none. `app/assets/tailwind/application.css:16` defines a class-based `dark` variant that nothing ever sets, so the 104 `dark:` classes on /home are dead. Either follow `prefers-color-scheme` site-wide or remove the dead classes. See this week's question.
- Reduced motion (lens 7): no `prefers-reduced-motion` handling. Smooth `scrollIntoView` in `waveform_controller.js:711` and `speaker_form_filler_controller.js:50`, and `transition-all` on cards.
- 200% text (lens 7, WCAG 1.4.4/1.4.10): /voice_recordings scrolls to 732px at 390 wide (sort select, long titles); a recording page's line text and `input#q` are clipped by `overflow-hidden`, and the h1 is `truncate`d.
- Small text and targets on /dictionary_entries (lens 7): 149 of 150 targets are under 44px, Source/Versions links are 20px, and the `#show_all` checkbox is 16px; 165 `text-xs` nodes.
- `/tags` returns raw JSON (`tags_controller.rb:9`), with no HTML page; the nav uses `/voice_recordings/tags` instead. (Lens 4/7.)
- Home page videos have no captions (WCAG 1.2.2); they need Irish text only the owner can supply.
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
| 2026-12-07 | 7. Accessibility and design polish | #258 page basics (tier 2), #259 line editing by keyboard and phone (tier 2), #260 accessible player + video captions (tier 2), #261 axe in CI (auto) |
