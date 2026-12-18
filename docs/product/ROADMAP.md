# Roadmap

Maintained by the architect (see `ARCHITECT.md`). Owner edits welcome.

## Now (approved / building)

- New this week (lens 8, ranked):
  - #280 MCP edits record who made them (`whodunnit` + `via`), `create_dictionary_entry` authorised, `/oauth/register` rate-limited, tool annotations, `docs/mcp.md` complete and tested (tier 1 `auto`)
  - #281 MCP answers without every segment: an entry ~2 KB instead of 154 KB, recording entries paged (tier 1 `auto`)
  - #282 API checked against its OpenAPI document in CI (openapi_first), `per_page` clamped, `web_url` + attribution on every item (tier 1 `auto`)
  - #283 private, versioned training datasets (AudioFolder layout + dataset card), admin download (tier 3, needs the owner)
- #276 axe in CI (#261): built, `needs-human` because it changes `.github/workflows` (the owner merges)
- #274 two unnamed icon controls (found by the axe check), #275 retire f258/f259/f260 once on for everyone: builder-filed, unlabelled, waiting for the owner to triage
- #121 simplify users: steps 1, 2 and 4 shipped; step 3 `blocked` on the owner's A/B answer
- #250 restore check from the S3 copy (owner's backlog, unlabelled)

## Next (proposed, awaiting decision)

Tier 3 waiting: #229, #283 (2 of a maximum of 6). `auto` unbuilt: #121 (blocked), #280, #281, #282 (4 of 6).

Owner-only actions:
1. Merge #276 (axe gate in CI) if you're happy for it to gate deploys
2. Switch on `f258_a11y_basics`, `f259_line_editing`, `f260_accessible_player` (axe finds every public page clean with them on); then #275 retires them
3. #229: approve, and choose A or B for speaker edits; #283: approve, ASR or Pap Ó Murchú TTS first
4. Triage #274 (suggest `auto`: small, found by CI)
5. Switch off Cloudflare Web Analytics on abairt.com (asked since 2026-11-23)
6. Optional Cloudflare Cache Rule for `assets.abairt.com` (from #188)
7. Flag rollouts: `f170_search_to_moment`, `f172_place_pages`, `f140_check_mode`, `f121_simple_signup`, `f171_mutation_search`, `f133_retranscribe`, and your own `redesign`
8. Flag cleanup: say whether `f81_listening_controls`, `f82_moment_links`, `f125_early_play` and `f126_android_version` are on for everyone

Shipped since last update:
- #258 page basics (#267), #259 line editing (#268), #260 accessible player and video captions (#271), all dark behind their flags
- #207 recordings filters and search in a fraction of a second (#263)
- websocket-driver 0.9.2 (#264), Dependabot minor/patch groups (#269, #270)
- Owner's own: `rerun_abair_asr` (#257), MCP locations (#266), admin transcription runs (#265), assistant suggestions as a tab with reject reasons (#272, #273), the redesign behind `redesign` (#277, #278) and an about page (#279)

## Later (ideas not yet worth a proposal)

- Browser hardening (lens 6, next): CSP is fully commented out, and so are `force_ssl`/`assume_ssl` (so there is no HSTS; checked live 2026-11-30), `config.hosts` and Permissions-Policy. Start with CSP in report-only mode.
- Speaker privacy (lens 6, needs the owner): `/users/:id` shows a speaker's "Location" (`address`) to anyone, and `/users` puts every speaker's `lat_lang` on a public map. There are no consent fields. The privacy notice (`docs/privacy.md`, 2023) says "no third-party services", but the app uses Sentry, OpenAI and Mailjet. Account deletion (`UsersController#destroy`) deletes nothing but says it did. See this week's digest question.
- Pipeline resilience (lens 1): `ApplicationJob` has no retry policy; only 2 of 26 jobs set `retry_on` or `discard_on`. TTS, diarization, Fotheidil, geocoding and OpenAI calls have no HTTP timeouts, and `Api::TextToSpeechController` calls TTS inside the request.
- Unpinned `yt-dlp` download in the `Dockerfile` (`releases/latest`), so builds aren't reproducible and there's a supply-chain risk. Pin a version and checksum it.
- Pipeline failure visibility: add a visible "transcription failed / retrying" state. `ServiceStatus` was retired in #218, so alerts on abair.ie outages need another source. (Lens 1.)
- Review throughput: 0 of 8,601 segments in the 20 newest recordings are checked. A fast review queue for unchecked segments, ordered by low ASR confidence once #75 exists. (Lens 3.)
- Public dataset release (lens 8, after #283 and consent): a speaker consent record and a public, licensed release (Hugging Face / Zenodo with a DOI) of consented speakers only. Needs the owner's consent design first.
- Course deep links (lens 8): link a line or recording to the matching Mayo Irish course lesson. Needs the course to expose stable lesson URLs; ask the course repo first.
- Tag changes aren't versioned: `DictionaryEntry` `has_paper_trail only:` leaves out tags, so `tag_entry` and UI tag edits have no history. (Lens 3/8.)
- `db/schema.rb` and `db/queue_schema.rb` are stale leftovers (schema format is `:sql`; `schema.rb` stops at 2026-03-31 and lacks `versions.via`, `entry_notes`). Delete them so nobody reads the wrong schema. (Tier 1 tidy-up.)
- MCP OAuth tokens: consider resource indicators (RFC 8707) and per-client revocation on an admin page, per the MCP authorization spec. (Lens 6/8.)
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
| 2026-12-14 | 8. Openness and integrations | #280 MCP provenance + annotations + docs (auto), #281 MCP payloads (auto), #282 API contract + attribution (auto), #283 private training datasets (tier 3) |
