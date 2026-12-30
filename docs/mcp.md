# MCP integration (Claude web)

Abairt exposes a [Model Context Protocol](https://modelcontextprotocol.io) server so that
Claude web (and other MCP clients) can act as a **translation assistant** over the whole
corpus: researching entries (confirmed and draft), recordings, speaker/dialect context and
translation history, and saving translations, tags and confirmations back. Access is
authorised with OAuth 2 provided by [Doorkeeper](https://github.com/doorkeeper-gem/doorkeeper)
and is **restricted to admin users** — the assistant sees and edits the entire corpus, so the
admin check is the read boundary; per-record writes are additionally governed by Pundit
policies and every edit is versioned (PaperTrail) and reversible, except tag changes, which
PaperTrail doesn't track on entries (see "Who made a change" below).

## Endpoints

| Purpose | Route |
| --- | --- |
| MCP Streamable HTTP transport | `POST/GET/DELETE /mcp` |
| Protected Resource Metadata (RFC 9728) | `GET /.well-known/oauth-protected-resource` |
| Authorization Server Metadata (RFC 8414) | `GET /.well-known/oauth-authorization-server` |
| Dynamic Client Registration (RFC 7591), 10 per IP per hour, then `429` | `POST /oauth/register` |
| Authorization / token (Doorkeeper) | `GET /oauth/authorize`, `POST /oauth/token` |

## Authorization flow

1. Claude `POST /mcp` without a token and receives `401` with a
   `WWW-Authenticate: Bearer resource_metadata="…"` header.
2. It fetches the protected-resource and authorization-server metadata documents.
3. It self-registers as a public client via `POST /oauth/register`
   (`token_endpoint_auth_method: "none"`, PKCE).
4. The user is sent through `/oauth/authorize`. If they are not signed in they are bounced
   through the existing magic-link login and returned to the consent screen afterwards.
5. Claude exchanges the code at `/oauth/token` (PKCE, no client secret) and calls `/mcp`
   with the bearer token.

Access tokens carry the `mcp` scope, expire after two hours and are refreshable. The token's
resource owner must be an **admin** user or the `/mcp` endpoint returns `401`.

## Tools

Tools live in `app/mcp/` and are thin adapters over the same models, services and Pundit
policies the rest of the app uses. Each subclasses `ApplicationTool` (which resolves the acting
admin, authorizes writes and serialises responses via the `Mcp::*` Alba serializers) and
registers itself, so `McpController` exposes the full set automatically.

Every tool has a short `title` and [tool annotations](https://modelcontextprotocol.io/specification/2025-06-18/server/tools#tool-annotations),
so a client can tell the ones that only read from the ones that write. Read tools are marked
`readOnlyHint: true`. Writes are marked `destructiveHint: false`, because every edit is
versioned and reversible, and `idempotentHint` as below. Only `rerun_abair_asr` is
`openWorldHint: true`, since it calls abair.ie; every other tool works on abairt's own corpus.
The hints are advisory: the admin check and Pundit are the real gate.

Every tool needs an admin token (see above). The Pundit column is the extra check a write
makes on the record it changes.

| Tool | Reads or writes | What it does | Pundit |
| --- | --- | --- | --- |
| `search_dictionary_entries` | read | Full-text search over the whole corpus, with filters (dialect, speaker, tag, accuracy status, has audio). | none |
| `get_dictionary_entry` | read | One entry in full: translation, dialect, speaker, tags, audio, a summary of its source recording, the 3 lines either side of it (`lines_around`), notes and edit history. | none |
| `list_recent_transcriptions` | read | The most recently updated entries, filterable. | none |
| `context_search` | read | Hybrid keyword and vector similarity search from an English description. | none |
| `get_voice_recording` | read | A recording with its dialect region, speakers, supplied transcripts and its entries (its lines) a page at a time. | none |
| `list_voice_recordings` | read | Recordings, newest first, filtered by title or description, each with counts of its segments and checked entries. | none |
| `get_speaker` | read | A user's dialect and role, and their recent entries. | none |
| `list_speakers` | read | Users with their dialect and role, filterable. | none |
| `list_tags` | read | The tag vocabulary with usage counts. | none |
| `list_locations` | read | Places speakers and recordings come from, with recording counts. | none |
| `get_location` | read | A place with its parent, the places within it and its recordings. | none |
| `list_rejected_suggestions` | read | Corrections of the Irish a person rejected, and why, so they aren't suggested again. | none |
| `list_retime_proposals` | read | New times proposed with `propose_retime` and what became of each (waiting, used, dismissed and why, undone). | none |
| `list_pending_suggestions` | read | The assistant's suggestions still waiting for a decision (text corrections, new times, supersessions), oldest first. | none |
| `list_supersession_proposals` | read | Repeated lines proposed for superseding with `propose_supersession` and what became of each (waiting, accepted, dismissed and why, undone). | none |
| `rerun_abair_asr` | read (calls abair.ie) | Runs abair.ie's current recogniser over a short clip and returns what it hears. Saves nothing. | none |
| `save_translation` | write, idempotent | Sets or replaces a translation (supplied or model-generated). Confirmed entries are locked; deconfirm first. | `DictionaryEntryPolicy#update?` |
| `set_entry_accuracy` | write, idempotent | Confirms or deconfirms an entry. | `DictionaryEntryPolicy#confirm?` / `#deconfirm?` |
| `tag_entry` | write, idempotent | Adds and removes tags. | `DictionaryEntryPolicy#update?` |
| `create_dictionary_entry` | write | Creates a new unconfirmed entry. | `DictionaryEntryPolicy#create?` |
| `save_transcription` | write, idempotent | Corrects an entry's Irish: saved on untouched machine ASR, otherwise put up for review. | `DictionaryEntryPolicy#update?` (applied), `TranscriptionRunPolicy#update?` (suggested) |
| `append_entry_note` | write | Adds a note to an entry, keeping earlier ones. | `DictionaryEntryPolicy#add_note?` |
| `propose_retime` | write, idempotent | Proposes new times for a line whose subtitle is in the wrong place. Never changes the entry: an admin uses or dismisses it. | `TranscriptionRunPolicy#update?` |
| `propose_supersession` | write, idempotent | Proposes superseding a line that repeats another line of its recording. Never changes either line: an admin accepts or dismisses it. | `TranscriptionRunPolicy#update?` |
| `accept_suggestion` | write | Accepts one suggestion, or a batch of up to 25 each on its own, on the admin's word in the conversation, with the same checks as the review page's accept button. Recorded as decided through the assistant. | `TranscriptionCandidatePolicy#update?` |
| `create_location` | write | Adds a place. | `LocationPolicy#create?` |
| `update_location` | write, idempotent | Corrects a place; only the fields given change. | `LocationPolicy#update?` |

`test/mcp/registry_test.rb` keeps this table and the code in step: it fails when a tool has no
title or annotations, has no row here, or a row names a tool that doesn't exist.

### Recordings: summaries and pages

A recording's raw diarized segments are never returned: a long recording's run to 150 KB, and
every tool that returns an entry also returns its recording. Instead a recording (in
`list_voice_recordings`, nested in an entry, and in `get_voice_recording`) carries
`segments_count`, `checked_count` (its confirmed entries) and `url` (its page on abairt.com).

- `get_dictionary_entry` adds `lines_around`: up to 3 lines before and 3 after the entry in
  the same recording, in time order (`id`, `irish`, `english`, `start`, `end`, `speaker`,
  `checked`). Empty when the entry has no recording or no times.
- `get_voice_recording` returns the recording's entries in time order, 100 at a time. It takes
  `offset` (default 0; a negative one counts as 0) and `limit` (default 100, at most 300), and
  answers with `entries_total`, `offset`, `limit` and `next_offset`. To read on, call again
  with `offset: next_offset`; it is `null` on the last page.

### Retiming lines

Some recordings have subtitles in the wrong place: a stretch of lines late or early by an amount
that varies, while other lines in the same recording are right. `propose_retime` fixes one line at
a time, and only through a person:

1. The assistant reads the line (`get_voice_recording` or `get_dictionary_entry`) and calls
   `propose_retime` with its id, the times it read (`expected_start`, `expected_end`), the new
   times (`start`, `end`) and its `evidence`. A confirmed line is refused: the assistant
   deconfirms it first with `set_entry_accuracy`.

   ```json
   {"id": 4512, "expected_start": 9.1, "expected_end": 13.8, "start": 12.5, "end": 17.25,
    "evidence": "The words begin at 12.5s; 9.1–12.5 is the end of the previous line, repeated."}
   ```

2. Nothing on the entry changes. The proposal is a pending `retime` candidate in the recording's
   open assistant run, on the same review page as its text suggestions (`review_url`), and is
   never accepted in bulk. The page shows the times now and proposed, both clips, the evidence
   and the lines around the new times.
3. An admin uses it (**Use new times**) or keeps the current times, with an optional note the
   assistant reads in `list_retime_proposals`. Using it (`Transcription::AcceptRetime`) checks
   the times again, refuses if the line's times or clip changed since or it was confirmed
   meanwhile, cuts the new clip, and only then saves the new times and attaches the new clip in
   one transaction (`Transcription::PublishTiming`). If the cut fails nothing changes. The old
   clip is kept, and the version is marked `via: "retime"`.
4. **Undo** on the review page (`Transcription::RevertRetime`) puts back the old times and the
   old clip together (`via: "retime_undo"`), while the line still has the retime's times and
   clip. Once the times are right, the line can be confirmed again.

From a console, the same services:

```ruby
admin = User.find_by(email: "...")
entry = DictionaryEntry.find(4512)
proposal = Transcription::ProposeRetime.new(entry, by: admin, expected_start: 9.1, expected_end: 13.8,
  region_start: 12.5, region_end: 17.25, evidence: "...")
proposal.call || proposal.error
Transcription::AcceptRetime.new(proposal.candidate, by: admin).tap(&:call).error  # nil when used
Transcription::RevertRetime.new(proposal.candidate.reload, by: admin).tap(&:call).error
```

`?t=` links to a recording stay absolute times in the recording; links rendered for a line use
its current times. Restoring an earlier version of a line puts back its text, never its times.

**Not yet:** lines that should be split in two or merged can't be proposed; the assistant notes
them with `append_entry_note`. Lines that repeat another line are superseded (below).

### Superseding repeated lines

Sometimes a passage of a recording's transcript was placed twice: the same words appear again,
later, where something else is spoken, and the read-along shows the wrong line. A line like that
can be **superseded** by the line it repeats. It is kept whole (its text, translation, clip,
notes, credit, history and id) but is left out wherever lines are shown, searched, counted or
trained on: the read-along and its regions, captions (VTT), the recording's list of lines and
its search, the transcript and transcriptions APIs, dictionary search, progress counts, the
check and segment queues, context search, and training and evaluation data
(`DictionaryEntry.active`). The recording's line counter and the import's segment limit still
count it, so the pipeline never re-creates it. Its own page still opens, saying which line is
kept in its place; review, history and these tools still show it, with `superseded_by`.

1. The assistant reads both lines (`get_dictionary_entry`) and calls `propose_supersession`
   with `duplicate_id`, `retained_id`, both lines as it read them and its `evidence`:

   ```json
   {"duplicate_id": 32143, "retained_id": 32010,
    "expected_duplicate": {"word_or_phrase": "…", "translation": "…", "region_start": "146.73",
      "region_end": "148.78", "updated_at": "2026-01-09T02:46:32.047Z"},
    "expected_retained": {"word_or_phrase": "…", "translation": "…", "region_start": "12.32",
      "region_end": "19.34", "updated_at": "2026-12-11T03:13:53.543Z"},
    "evidence": "Repeats 32010's words at 146s, where 32026 is spoken (confirmed by ear)."}
   ```

   Refused: no evidence, a line superseding itself, lines of different recordings, a duplicate
   with no times, already superseded or that other lines are superseded by (no chains, so no
   cycles), a retained line that is itself superseded, a confirmed duplicate (deconfirm it
   first), or either line changed since it was read. Overlapping times are never evidence on
   their own: two people can speak at once.
2. Nothing changes. The proposal is a pending `supersede` candidate in the recording's open
   assistant run, kept with a snapshot of both lines (`Transcription::LineSnapshot`), and is
   never accepted in bulk. Its card shows both lines' clips, their moments in the recording,
   text, times, speaker, credit and notes, how their words differ, the other lines shown at
   that moment, and other proposals over the same stretch. A credited duplicate is allowed,
   with a warning.
3. An admin accepts it (**Supersede by line …**) or keeps both, with an optional note the
   assistant reads in `list_supersession_proposals`. Accepting
   (`Transcription::AcceptSupersession`) locks both lines and refuses if either differs in any
   way from the snapshot (text, translation, times, speaker, credit, confirmation, clip,
   supersession, last update), then sets the duplicate's `superseded_by` and marks the proposal
   accepted in one transaction (`via: "supersede"`).
4. **Undo** (`Transcription::RevertSupersession`) makes the line active again
   (`via: "supersede_undo"`), while it is still superseded by the same line and hasn't been
   changed since. Restoring an earlier version of a line never changes whether it is superseded,
   and a line other lines are superseded by can't be deleted.

```ruby
proposal = Transcription::ProposeSupersession.new(DictionaryEntry.find(32143), retained: DictionaryEntry.find(32010),
  by: admin, expected: {...}, expected_retained: {...}, evidence: "...")
proposal.call || proposal.error
Transcription::AcceptSupersession.new(proposal.candidate, by: admin).tap(&:call).error  # nil when accepted
Transcription::RevertSupersession.new(proposal.candidate.reload, by: admin).tap(&:call).error
```

### Going through suggestions with the assistant

`list_pending_suggestions` lists every suggestion still waiting in the assistant's runs, oldest
first: corrections of the Irish (`kind` "text"), new times ("times") and supersessions
("supersede"), each with what it would change, its evidence, whether the line is confirmed and
its `review_url`. Filter by `voice_recording_id` or `kind`.

`accept_suggestion` accepts what the admin tells the assistant to accept in the conversation,
after hearing it on the review page or reading it: one by `suggestion_id`, or a batch of up to 25
with `suggestions` (`[{suggestion_id, current_text}]`). It is the review page's accept button:
`Transcription::AcceptCandidate` with every check (already decided, confirmed line, the line
changed since it was read or proposed; a text suggestion needs the `current_text` the assistant
read). In a batch each is accepted on its own, in order: one refused doesn't stop the others, and
the answer gives each one's `outcome` and `reason`, with counts. It is never used on the
assistant's own judgment, nor for more than the admin named. The candidate records `resolved_by` (the admin) and `resolved_via: "mcp"`, shown on the
review card as "through the assistant" and as `decided_through: "assistant"` in the list tools;
versions keep the service's own `via` (`mcp_suggestion`, `retime`, `supersede`). Text changes are
restored from the line's versions; new times and supersessions are undone on the review page.

### Who made a change

Every edit made through the MCP is recorded in the PaperTrail history against the admin who
connected the assistant (`whodunnit`), with `via` saying it came through the assistant:

- `via: "mcp"`: a change to an entry's Irish (`save_transcription`). Changes to places are
  marked `"mcp"` too, as they have been since the location tools shipped.
- `via: "mcp_tool"`: every other write to an entry (translations, confirmations, new entries).
- `via: "mcp_suggestion"`: an assistant suggestion a person used, on the review page or through `accept_suggestion` (the candidate's `resolved_via` says which).
- `via: "retime"` / `"retime_undo"`: new times a person used on the review page, and their undo,
  recorded against that person.
- `via: "supersede"` / `"supersede_undo"`: a repeated line a person superseded on the review
  page, and its undo, recorded against that person.

The admin **Assistant edits** page lists the changes to entries' Irish: the ones the assistant
applied (`"mcp"`) and its suggestions a person used (`"mcp_suggestion"`). Translations,
confirmations and places don't appear there.

An entry's version history shows the admin's name, and admins also see "(by the assistant)".
Notes added with `append_entry_note` are their own rows and record their author and `via`
there. Tags aren't among the fields PaperTrail tracks on entries, so a tag change through
`tag_entry` records no version (as for tag changes made in the app).

## Connecting from Claude web

Add a custom connector pointing at `https://<host>/mcp`. Claude handles registration and the
OAuth handshake automatically; sign in with your abairt account when prompted.

## Managing clients

Registered OAuth applications are available through Doorkeeper's admin UI at
`/oauth/applications` (admin users only).
