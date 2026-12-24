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
| `rerun_abair_asr` | read (calls abair.ie) | Runs abair.ie's current recogniser over a short clip and returns what it hears. Saves nothing. | none |
| `save_translation` | write, idempotent | Sets or replaces a translation (supplied or model-generated). Confirmed entries are locked; deconfirm first. | `DictionaryEntryPolicy#update?` |
| `set_entry_accuracy` | write, idempotent | Confirms or deconfirms an entry. | `DictionaryEntryPolicy#confirm?` / `#deconfirm?` |
| `tag_entry` | write, idempotent | Adds and removes tags. | `DictionaryEntryPolicy#update?` |
| `create_dictionary_entry` | write | Creates a new unconfirmed entry. | `DictionaryEntryPolicy#create?` |
| `save_transcription` | write, idempotent | Corrects an entry's Irish: saved on untouched machine ASR, otherwise put up for review. | `DictionaryEntryPolicy#update?` (applied), `TranscriptionRunPolicy#update?` (suggested) |
| `append_entry_note` | write | Adds a note to an entry, keeping earlier ones. | `DictionaryEntryPolicy#add_note?` |
| `propose_retime` | write, idempotent | Proposes new times for a line whose subtitle is in the wrong place. Never changes the entry: an admin uses or dismisses it. | `TranscriptionRunPolicy#update?` |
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

**Not yet:** lines that repeat an earlier passage, and lines that should be split in two or merged,
can't be proposed. They need a reviewable "replaced by" link between entries that keeps the
originals, their translations, notes and evaluations; until then the assistant notes them with
`append_entry_note`. Duplicate text alone is never taken as proof that a line is redundant.

### Who made a change

Every edit made through the MCP is recorded in the PaperTrail history against the admin who
connected the assistant (`whodunnit`), with `via` saying it came through the assistant:

- `via: "mcp"`: a change to an entry's Irish (`save_transcription`). Changes to places are
  marked `"mcp"` too, as they have been since the location tools shipped.
- `via: "mcp_tool"`: every other write to an entry (translations, confirmations, new entries).
- `via: "mcp_suggestion"`: an assistant suggestion a person used on the review page.
- `via: "retime"` / `"retime_undo"`: new times a person used on the review page, and their undo,
  recorded against that person.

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
