# Roadmap

Maintained by the architect (see `ARCHITECT.md`). Owner edits welcome.

## Now (approved / building)

- New this week (lens 2, ranked):
  - #313 read along follows without fighting: acts only when the line changes, stops when the listener scrolls, "Back to the current line" pill, reduced motion (tier 2, `f313_follow_along`)
  - #314 the player says loading / buffering / couldn't play, with Try again, on the recording page and Listen cards (tier 2, `f314_player_status`)
  - #315 compact docked player on phones: one row plus a More sheet, at most 112 px instead of 211 px (tier 2, `f315_compact_player`)
  - #316 self-host the Leaflet/MarkerCluster/autoComplete stylesheets and load them only where used, so no page blocks on unpkg/jsDelivr (tier 1 `auto`)
- Last week's #293, #294, #295 shipped (#298, #308, #310). The owner shipped retime review (#305), supersede review (#309) and the R2 checksum fix (#307). The builder shipped security bumps #299/#300, #304/#306 and #311/#312.
- #303 mailjet 2.0.0 (major runtime bump): `needs-human`, the builder found no code changes needed
- #276 axe in CI (#261): built, `needs-human` because it changes `.github/workflows` (the owner merges)
- #274 two unnamed icon controls, #275 retire f258/f259/f260 once on for everyone: builder-filed, unlabelled, waiting for the owner to triage
- #121 simplify users: steps 1, 2 and 4 shipped; step 3 `blocked` on the owner's A/B answer
- #250 restore check from the S3 copy (owner's backlog, unlabelled)

## Next (proposed, awaiting decision)

Tier 3 waiting: #229, #283, #296 (3 of a maximum of 6). `auto` unbuilt: #121 (blocked), #261 (built as #276), #313, #314, #315, #316 (6 of 6). Next week opens no new `auto` items unless the builder has caught up.

Owner-only actions:
1. Switch on `f258_a11y_basics`, `f259_line_editing`, `f260_accessible_player`; then #275 retires them. Checked live 2026-12-28 with all three off for visitors: every recording page scrolls 36 px sideways at 390 wide, because the "Play this line" button is pushed off-screen (`f260` adds the missing `min-w-0`/`flex-wrap`). Without `f259`, every line also ships a hidden edit form, with the recording's speaker list, to anonymous visitors.
2. #296: approve, and pick (or let the builder offer) 30 s of Pap from #207 for the voiceprint
3. #283: approve, ASR or Pap Ó Murchú TTS first
4. Merge #276 (axe gate in CI) and decide #303 (mailjet 2.0.0)
5. #229: approve, and choose A or B for speaker edits
6. Triage #274 (suggest `auto`)
7. Switch off Cloudflare Web Analytics on abairt.com: the browser still requested `static.cloudflareinsights.com` on 2026-12-28 (asked since 2026-11-23)
8. Optional Cloudflare Cache Rule for `assets.abairt.com` (from #188)
9. Flag rollouts: `f172_place_pages`, `f140_check_mode`, `f121_simple_signup`, `f171_mutation_search`, `f133_retranscribe`
10. Flags seen on for anonymous visitors on 2026-12-28: `f81_listening_controls`, `f82_moment_links`, `f125_early_play`, `f170_search_to_moment`, `redesign`. If they are still on at the 2027-01-11 run, the architect opens `auto` cleanup issues (`redesign` last, as its own sequence). `f126_android_version` can't be seen from outside: say if it's on.

## Later (ideas not yet worth a proposal)

- Browser hardening (lens 6, next): CSP is fully commented out, and so are `force_ssl`/`assume_ssl` (so there is no HSTS; checked live 2026-11-30), `config.hosts` and Permissions-Policy. Start with CSP in report-only mode.
- Speaker privacy (lens 6, needs the owner): `/users/:id` shows a speaker's "Location" (`address`) to anyone, and `/users` puts every speaker's `lat_lang` on a public map. There are no consent fields. The privacy notice (`docs/privacy.md`, 2023) says "no third-party services", but the app uses Sentry, OpenAI and Mailjet. Account deletion (`UsersController#destroy`) deletes nothing but says it did. See this week's digest question.
- Pipeline resilience leftovers (lens 1, after #293/#294): `Api::TextToSpeechController` calls TTS inside the request; `ProcessDiarizationSegmentJob` does snippet, translation, tagging and embedding inline (split into idempotent steps if #293's retries expose partial lines); `ProcessVoiceRecordingEntryJob` translates one line a minute as the safety net.
- Unpinned `yt-dlp` download in the `Dockerfile` (`releases/latest`), so builds aren't reproducible and there's a supply-chain risk. Pin a version and checksum it.
- Pipeline status for uploaders (lens 1, after #295): the recording page's import badge for non-admin uploaders, if uploads open up beyond the owner.
- Machine translation is hard-coded to `gpt-4.1` in `TranslationService` with no model recorded per line (the raw output is recoverable from PaperTrail versions). Record provider/model like `AsrHypothesis` if the owner wants MT measured. (Lens 1, ask first.)
- Speaker reassignment (`VoiceRecordings::SpeakersController#update`) uses `update_all`, so naming a voice leaves no version. Version it, or log it, before #296 makes it common. (Lens 3.)
- abair.ie API docs (api.abair.ie) are unreachable from these sessions; check whether v4 offers a completion webhook, which would replace #294's polling. (Lens 1.)
- Review throughput: 0 of 8,601 segments in the 20 newest recordings are checked. A fast review queue for unchecked segments, ordered by low ASR confidence once #75 exists. (Lens 3.)
- Public dataset release (lens 8, after #283 and consent): a speaker consent record and a public, licensed release (Hugging Face / Zenodo with a DOI) of consented speakers only. Needs the owner's consent design first.
- Course deep links (lens 8): link a line or recording to the matching Mayo Irish course lesson. Needs the course to expose stable lesson URLs; ask the course repo first.
- Tag changes aren't versioned: `DictionaryEntry` `has_paper_trail only:` leaves out tags, so `tag_entry` and UI tag edits have no history. (Lens 3/8.)
- `db/schema.rb` and `db/queue_schema.rb` are stale leftovers (schema format is `:sql`; `schema.rb` stops at 2026-03-31 and lacks `versions.via`, `entry_notes`). Delete them so nobody reads the wrong schema. (Tier 1 tidy-up.)
- MCP OAuth tokens: consider resource indicators (RFC 8707) and per-client revocation on an admin page, per the MCP authorization spec. (Lens 6/8.)
- Long-file handling from `TODO.md`: split uploads over ~10 minutes and set an upload size limit. (Lens 3/5.)
- R2 public bucket and Cloudflare CDN for audio, from `TODO.md` "Asset caching": media already plays from `assets.abairt.com`; only the owner's Cache Rule is left (#188). (Lens 5.)
- npm advisories aren't covered by the nightly check (lens 6, next): GitHub reported 12 Dependabot alerts (8 high) on 2026-12-28. bundler-audit sees 3 high nokogiri advisories (fixed in 1.19.8; the builder's nightly check should file these). `npm audit --package-lock-only` finds 4 high: braces, dompurify 3.4.17, picomatch, source-map-js. These are build-time packages (`csso-cli`, npm `trix`); runtime Trix comes from the `action_text-trix` gem. Add `npm audit` to the nightly check, or drop the npm packages nothing uses.
- Keep listening while browsing (lens 2): a player that survives Turbo navigation (`data-turbo-permanent` mini player), as streaming apps do. Large; after #313–#315 settle.
- Resume where you left off (lens 2, needs the owner): remember a listener's position per recording in the browser only (localStorage, never sent, like the captions choice). Ask first whether this counts as tracking under #74.
- Placeholder voice names ("SPEAKER_03_201") show to listeners on every line. Showing "Unnamed voice" instead is presentation only; wait for #296 first. (Lens 2/3.)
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
| 2026-12-21 | 1. Transcription pipeline | #293 retries + import crash + kept errors (auto), #294 deploy-safe waits (auto), #295 admin Processing filter (auto), #296 voiceprint speaker matching (tier 3) |
| 2026-12-28 | 2. Listening experience and mobile UX | #313 follow along without fighting (tier 2), #314 player loading/buffering/failure states (tier 2), #315 compact phone player (tier 2), #316 self-hosted map/autocomplete CSS (auto) |
