# Abairt

**A corpus of recordings of Mayo Irish, transcribed and translated by its community**

[![Live Demo](https://img.shields.io/badge/demo-live-brightgreen)](https://abairt.com)
[![License](https://img.shields.io/badge/license-PolyForm_Noncommercial-blue)](LICENSE)
[![Ruby](https://img.shields.io/badge/ruby-3.4-red)](https://www.ruby-lang.org/)
[![Rails](https://img.shields.io/badge/rails-7.1-red)](https://rubyonrails.org/)

Abairt is an open-source platform for collecting, transcribing and searching recordings of native Irish speakers from Mayo. Learning tools live in the separate Mayo Irish course, which builds on this corpus through the API.

## ✨ Features

### 🎙️ Voice & Audio Processing
- **Voice Recording Management** - Upload, transcribe, and manage Irish language recordings
- **Speaker Diarization** - Automatically identify and separate different speakers using Pyannote.ai
- **Audio Import** - Support for YouTube, RTÉ.ie, and Canuint.ie content import
- **Text-to-Speech** - Generate Irish pronunciations using Abair.ie TTS
- **Speech-to-Text** - Transcribe audio using TCD Phonetics ASR service

### 📚 Dictionary & Language Tools
- **Collaborative Dictionary** - User-generated Irish-English dictionary entries
- **Smart Tagging** - AI-powered automatic tagging of content
- **Full-Text Search** - Fast FTS5-powered search across all content
- **CSV Export** - Export dictionary entries as CSV

### 🌍 Community
- **User Authentication** - Secure user accounts and permissions
- **Translator Leaderboard** - Gamified contribution tracking
- **Admin Panel** - Comprehensive administrative interface

### 🔧 Technical Features
- **AI Integration** - OpenAI GPT for vocabulary extraction and translation
- **Service Monitoring** - Real-time health monitoring of external APIs
- **Email System** - Mailjet-powered email notifications and broadcasts
- **Responsive Design** - Modern UI with Tailwind CSS and Hotwire
- **API Endpoints** - RESTful API for external integrations

## 🚀 Quick Start

### Prerequisites

- Ruby 3.4+
- Node.js and npm
- Docker and Docker Compose
- SQLite 3 (primary database)

### Local Development Setup

1. **Clone the repository**
   ```bash
   git clone https://github.com/seocahill/abairt
   cd abairt
   ```

2. **Install dependencies**
   ```bash
   bundle install
   npm install
   ```

3. **Start services with Docker**
   ```bash
   docker-compose up -d
   ```

4. **Setup database**
   ```bash
   rails db:prepare
   rails db:seed  # Optional: load sample data
   ```

5. **Install external tools**
   ```bash
   # For YouTube import functionality
   pip install yt-dlp
   ```

6. **Start the server**
   ```bash
   rails server
   ```

7. **Visit** http://localhost:3000

### Environment Configuration

Create a `.env` file with required credentials:

```bash
# External Services
OPENAI_ACCESS_TOKEN=your_openai_compatiable_api_key
MAILJET_API_KEY=your_mailjet_key
MAILJET_SECRET_KEY=your_mailjet_secret

# For production proxy (optional)
PROXY_HOST=your_proxy_host
PROXY_USER=your_proxy_user
PROXY_PASS=your_proxy_password
PROXY_PORT=10001

# Sentry error tracking (optional)
SENTRY_DSN=your_sentry_dsn
```

## 🏗️ Architecture

### Database
- **Primary**: SQLite with Litestack for production performance
- **FTS**: Full-text search via SQLite FTS5 virtual tables
- **Backups**: Litestream streams every change to S3, with a monthly restore check (see [Backups and restore](#backups-and-restore))

### Key Models
- **DictionaryEntry** - Core translation pairs with metadata
- **VoiceRecording** - Audio files with transcriptions and speakers
- **User** - Authentication and user management
- **ServiceStatus** - Health monitoring for external APIs

### External Services
- **Abair.ie** - Irish text-to-speech synthesis
- **TCD Phonetics** - Automatic speech recognition
- **Pyannote.ai** - Speaker diarization and identification
- **OpenAI GPT** - AI-powered content analysis and translation

## 🔧 Development

### Testing
```bash
# Run full test suite
rails test

# Run specific test files
rails test test/models/dictionary_entry_test.rb
```

### Database Management

**PostgreSQL to SQLite migration**:
```bash
gem install sequel
sequel -C postgres://postgres@localhost:5432/abairt_development sqlite://db/development.sqlite3
```

**FTS index maintenance**:
```bash
rails runner "
ActiveRecord::Base.connection.execute(\"INSERT INTO fts_dictionary_entries(fts_dictionary_entries) VALUES('rebuild')\")
"
```

### Service Monitoring
```bash
# Manual service health check
bundle exec rake cron:monitor_services

# View status page
open http://localhost:3000/status
```

### Debugging Fotheidil Transcription

Transcription runs against the Abair API v4 (<https://api.abair.ie/v4/docs>), so
it is debuggable straight from the console — no browser involved:

```ruby
Fotheidil::ApiService.new.key_status
# => {"tier" => "basic", "status" => "active", "tokens_left" => 499987, ...}

Fotheidil::ProcessVideoOperation.call(voice_recording: VoiceRecording.find(210))
```

See [docs/fotheidil_architecture.md](docs/fotheidil_architecture.md) for the
pipeline, the segment shape and the API's quirks.

## 📦 Deployment

The application supports Docker-based deployment and is production-ready with:
- SQLite database with Litestack for production performance
- Background job processing via Litequeue
- Comprehensive error tracking and monitoring
- Asset compilation and optimization

### Docker Deployment
```bash
docker-compose -f docker-compose.prod.yml up -d
```

### Backups and restore

Every database lives in `storage/` (`config/database.yml`), which production
mounts as the `abairt_db` volume. [Litestream](https://litestream.io), through
the [`litestream` gem](https://github.com/fractaledmind/litestream-ruby),
streams every change in the `primary` and `vectors` databases to S3 within a
second, under `litestream/` in the replica bucket, keeping 30 days with a full
snapshot each day (`config/litestream.yml`). The `queue` database is not
replicated: Solid Queue rebuilds it.

Litestream runs inside Puma (the gem's Puma plugin, `config/puma.rb`) in
production. It starts only once a replica bucket is in the credentials, since
Puma stops whenever Litestream exits. Add these with `bin/rails credentials:edit`:

```yaml
litestream:
  replica_bucket: abairt-db
  replica_region: eu-west-1   # optional: Litestream looks it up if left out
  replica_key_id: ...
  replica_access_key: ...
```

Switching over from the snapshot backups (#230), in this order:

1. Add the credentials above and deploy, then check the admin **Backups**
   page is green for both databases.
2. Remove the old `backup` service, which the deploy doesn't touch:
   `docker service rm abairt_backup` (or `docker stack deploy` the compose file).
3. The old snapshots in `storage/backups/` on the volume and under
   `s3://abairt-db/backups/` are no longer written or pruned; delete them once
   Litestream has a few days of history.

The admin **Backups** page (`/admin/backup`, and its card on the admin
overview) shows whether Litestream is running and, for each database, its
local status, the last write and the newest file in S3. It turns red when
Litestream isn't set up or running, a change hasn't reached S3 within 5
minutes, or level-0 files linger in S3 for over 15 minutes (a sign of stuck
compaction). From a
console: `BackupStatus.new.problem` or `ReplicaStatus.new(:primary).problem`.

On the 1st of every month `DatabaseRestoreCheckJob` restores the newest
`primary` from S3 to a temp file, checks its integrity and compares row
counts with live. Run it by hand with `DatabaseRestoreCheck.new.call`.

To restore `primary` (the same steps work for `vectors`, with
`storage/vectors_production.sqlite3`):

1. Stop the app: `docker service scale abairt_rails=0`
2. Move the database, its `-wal` and `-shm` files and Litestream's local state for it aside (Litestream starts its local state afresh):
   `docker run --rm -v abairt_db:/data alpine sh -c 'mkdir -p /data/pre-restore && mv /data/production.sqlite3* /data/.production.sqlite3-litestream /data/pre-restore/'`
3. Restore from S3 into the volume, as the app's user:
   `docker run --rm -v abairt_db:/rails/storage -v "$PWD/config/master.key":/rails/config/master.key:ro ghcr.io/seocahill/abairt:latest ./bin/rails litestream:restore -- --database=storage/production.sqlite3`
   (add `-timestamp 2026-12-01T00:00:00Z` to restore an earlier moment)
4. Start the app: `docker service scale abairt_rails=1`

To get a copy to look at locally, restore to another path instead:
`bin/rails litestream:restore -- --database=storage/production.sqlite3 -o tmp/production-copy.sqlite3`.

## 🤝 Contributing

We welcome contributions! Please:

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Make your changes following Rails conventions
4. Add tests for new functionality
5. Ensure all tests pass (`rails test`)
6. Commit your changes (`git commit -m 'Add amazing feature'`)
7. Push to your branch (`git push origin feature/amazing-feature`)
8. Open a Pull Request

### Development Guidelines
- Follow Rails conventions and idioms
- Use existing patterns and services
- Write tests for new features
- Update documentation as needed
- Check for existing gems before creating custom solutions

## 📄 License

The code is source-available under the [PolyForm Noncommercial License
1.0.0](LICENSE). You are welcome to fork it, host your own, and upload your own
recordings, as long as it is not for commercial gain: no charging for it, no
paid tiers, no adverts. It is not "open source" in the OSI sense, because it
forbids commercial use. For a commercial licence, get in touch.

The recordings, transcripts and API on abairt.com are **not** covered by that
licence. Charging for access to them, or reselling or proxying the API, is not
allowed. See [DATA_AND_API_TERMS.md](DATA_AND_API_TERMS.md).

## 🙏 Acknowledgments

- **Abair.ie** - Irish TTS service
- **TCD Phonetics** - Speech recognition
- **Pyannote.ai** - Speaker diarization
- **RTÉ** - Irish media content
- **OpenAI** - AI language processing
- Irish language community and contributors

## 📞 Support

- **Issues**: Report bugs and request features via GitHub Issues
- **Status Page**: Monitor service health at `/status`

---

**Abairt** - Recordings of Mayo Irish, in its speakers' own voices 🇮🇪
