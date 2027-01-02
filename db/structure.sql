CREATE TABLE `ar_internal_metadata` (`key` varchar(255) NOT NULL, `value` varchar(255), `created_at` timestamp NOT NULL, `updated_at` timestamp NOT NULL, PRIMARY KEY (`key`));
CREATE TABLE `schema_migrations` (`version` varchar(255) NOT NULL, PRIMARY KEY (`version`));
CREATE TABLE `active_storage_attachments`(`id` integer DEFAULT (NULL) NOT NULL PRIMARY KEY AUTOINCREMENT, `name` varchar(255) DEFAULT (NULL) NOT NULL, `record_type` varchar(255) DEFAULT (NULL) NOT NULL, `record_id` bigint DEFAULT (NULL) NOT NULL, `blob_id` bigint DEFAULT (NULL) NOT NULL, `created_at` timestamp DEFAULT (NULL) NOT NULL, CONSTRAINT `fk_rails_c3b3935057` FOREIGN KEY (`blob_id`) REFERENCES `active_storage_blobs`(`id`));
CREATE TABLE `active_storage_variant_records`(`id` integer DEFAULT (NULL) NOT NULL PRIMARY KEY AUTOINCREMENT, `blob_id` bigint DEFAULT (NULL) NOT NULL, `variation_digest` varchar(255) DEFAULT (NULL) NOT NULL, CONSTRAINT `fk_rails_993965df05` FOREIGN KEY (`blob_id`) REFERENCES `active_storage_blobs`(`id`));
CREATE TABLE `rang_entries`(`id` integer DEFAULT (NULL) NOT NULL PRIMARY KEY AUTOINCREMENT, `rang_id` bigint DEFAULT (NULL) NOT NULL, `dictionary_entry_id` bigint DEFAULT (NULL) NOT NULL, `created_at` timestamp DEFAULT (NULL) NOT NULL, `updated_at` timestamp DEFAULT (NULL) NOT NULL, CONSTRAINT `fk_rails_6e0c965f93` FOREIGN KEY (`dictionary_entry_id`) REFERENCES `dictionary_entries`(`id`), CONSTRAINT `fk_rails_3dfa1b15d2` FOREIGN KEY (`rang_id`) REFERENCES `rangs`(`id`));
CREATE TABLE `rangs`(`id` integer DEFAULT (NULL) NOT NULL PRIMARY KEY AUTOINCREMENT, `name` varchar(255) DEFAULT (NULL) NULL, `user_id` bigint DEFAULT (NULL) NOT NULL, `created_at` timestamp DEFAULT (NULL) NOT NULL, `updated_at` timestamp DEFAULT (NULL) NOT NULL, `url` varchar(255) DEFAULT (NULL) NULL, `meeting_id` varchar(255) DEFAULT (NULL) NULL, `time` timestamp DEFAULT (NULL) NULL, "grupa_id" varchar, "start_time" datetime, "end_time" datetime, "context" integer, CONSTRAINT `fk_rails_0f519c8255` FOREIGN KEY (`user_id`) REFERENCES `users`(`id`));
CREATE UNIQUE INDEX `index_active_storage_attachments_uniqueness` ON `active_storage_attachments` (`record_type`, `record_id`, `name`, `blob_id`);
CREATE INDEX `index_active_storage_attachments_on_blob_id` ON `active_storage_attachments` (`blob_id`);
CREATE UNIQUE INDEX `index_active_storage_variant_records_uniqueness` ON `active_storage_variant_records` (`blob_id`, `variation_digest`);
CREATE INDEX `index_rang_entries_on_rang_id` ON `rang_entries` (`rang_id`);
CREATE INDEX `index_rang_entries_on_dictionary_entry_id` ON `rang_entries` (`dictionary_entry_id`);
CREATE INDEX `index_rangs_on_user_id` ON `rangs` (`user_id`);
CREATE TABLE _litestream_seq (id INTEGER PRIMARY KEY, seq INTEGER);
CREATE TABLE _litestream_lock (id INTEGER);
CREATE INDEX "index_rangs_on_grupa_id" ON "rangs" ("grupa_id");
CREATE TABLE IF NOT EXISTS "tags" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar, "created_at" datetime, "updated_at" datetime, "taggings_count" integer DEFAULT 0);
CREATE TABLE IF NOT EXISTS "taggings" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "tag_id" integer, "taggable_type" varchar, "taggable_id" integer, "tagger_type" varchar, "tagger_id" integer, "context" varchar(128), "created_at" datetime, "tenant" varchar(128), CONSTRAINT "fk_rails_9fcd2e236b"
FOREIGN KEY ("tag_id")
  REFERENCES "tags" ("id")
);
CREATE UNIQUE INDEX "index_tags_on_name" ON "tags" ("name");
CREATE UNIQUE INDEX "taggings_idx" ON "taggings" ("tag_id", "taggable_id", "taggable_type", "context", "tagger_id", "tagger_type");
CREATE INDEX "taggings_taggable_context_idx" ON "taggings" ("taggable_id", "taggable_type", "context");
CREATE INDEX "index_taggings_on_tag_id" ON "taggings" ("tag_id");
CREATE INDEX "index_taggings_on_taggable_id" ON "taggings" ("taggable_id");
CREATE INDEX "index_taggings_on_taggable_type" ON "taggings" ("taggable_type");
CREATE INDEX "index_taggings_on_tagger_id" ON "taggings" ("tagger_id");
CREATE INDEX "index_taggings_on_context" ON "taggings" ("context");
CREATE INDEX "index_taggings_on_tagger_id_and_tagger_type" ON "taggings" ("tagger_id", "tagger_type");
CREATE INDEX "taggings_idy" ON "taggings" ("taggable_id", "taggable_type", "tagger_id", "context");
CREATE INDEX "index_taggings_on_tenant" ON "taggings" ("tenant");
CREATE TABLE IF NOT EXISTS "conversations" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "user_id" integer NOT NULL, "voice_recording_id" integer NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_7c15d62a0a"
FOREIGN KEY ("user_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_187b29de5c"
FOREIGN KEY ("voice_recording_id")
  REFERENCES "voice_recordings" ("id")
);
CREATE INDEX "index_conversations_on_user_id" ON "conversations" ("user_id");
CREATE INDEX "index_conversations_on_voice_recording_id" ON "conversations" ("voice_recording_id");
CREATE TABLE IF NOT EXISTS "active_storage_blobs" ("id" integer NOT NULL PRIMARY KEY, "key" varchar(255) NOT NULL, "filename" varchar(255) NOT NULL, "content_type" varchar(255) DEFAULT NULL, "metadata" text DEFAULT NULL, "service_name" varchar(255) NOT NULL, "byte_size" integer NOT NULL, "checksum" varchar(255) DEFAULT NULL, "created_at" datetime NOT NULL);
CREATE UNIQUE INDEX "index_active_storage_blobs_on_key" ON "active_storage_blobs" ("key");
CREATE TABLE IF NOT EXISTS "versions" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "item_type" varchar NOT NULL, "item_id" bigint NOT NULL, "event" varchar NOT NULL, "whodunnit" varchar, "object" json, "created_at" datetime(6), "via" varchar);
CREATE INDEX "index_versions_on_item_type_and_item_id" ON "versions" ("item_type", "item_id");
CREATE TABLE IF NOT EXISTS "action_text_rich_texts" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar NOT NULL, "body" text, "record_type" varchar NOT NULL, "record_id" bigint NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_action_text_rich_texts_uniqueness" ON "action_text_rich_texts" ("record_type", "record_id", "name");
CREATE TABLE IF NOT EXISTS "dictionary_entries" ("id" integer NOT NULL PRIMARY KEY, "word_or_phrase" varchar(255) DEFAULT NULL, "translation" varchar(255) DEFAULT NULL, "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL, "region_start" decimal DEFAULT NULL, "region_end" decimal DEFAULT NULL, "region_id" varchar DEFAULT NULL, "voice_recording_id" integer DEFAULT NULL, "speaker_id" integer DEFAULT NULL, "user_id" integer NOT NULL, "quality" integer DEFAULT 0 NOT NULL, "standard_irish" varchar DEFAULT NULL, "notes" text DEFAULT NULL, "translator_id" integer DEFAULT NULL, "status" integer DEFAULT 0 NOT NULL, "accuracy_status" integer DEFAULT 0 NOT NULL, superseded_by_id integer DEFAULT NULL REFERENCES dictionary_entries(id), superseded_at datetime(6) DEFAULT NULL, CONSTRAINT "fk_rails_43cc55d212"
FOREIGN KEY ("user_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_c0a955f533"
FOREIGN KEY ("translator_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_dictionary_entries_on_voice_recording_id" ON "dictionary_entries" ("voice_recording_id");
CREATE INDEX "index_dictionary_entries_on_speaker_id" ON "dictionary_entries" ("speaker_id");
CREATE INDEX "index_dictionary_entries_on_user_id" ON "dictionary_entries" ("user_id");
CREATE INDEX "index_dictionary_entries_on_translator_id" ON "dictionary_entries" ("translator_id");
CREATE INDEX "index_dictionary_entries_on_superseded_by_id" ON "dictionary_entries" ("superseded_by_id");
CREATE TABLE IF NOT EXISTS "service_statuses" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "service_name" varchar NOT NULL, "status" varchar NOT NULL, "response_time" decimal(10,3), "error_message" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE INDEX "index_service_statuses_on_service_name" ON "service_statuses" ("service_name");
CREATE INDEX "index_service_statuses_on_created_at" ON "service_statuses" ("created_at");
CREATE INDEX "index_service_statuses_on_service_name_and_created_at" ON "service_statuses" ("service_name", "created_at");
CREATE TABLE IF NOT EXISTS "emails" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "subject" varchar, "message" text, "sent_at" datetime(6), "sent_by_id" integer NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_db2525f931"
FOREIGN KEY ("sent_by_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_emails_on_sent_by_id" ON "emails" ("sent_by_id");
CREATE TABLE IF NOT EXISTS "media_imports" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "url" varchar NOT NULL, "title" varchar NOT NULL, "headline" text, "description" text, "status" integer DEFAULT 0 NOT NULL, "error_message" text, "imported_at" datetime(6), "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE INDEX "index_media_imports_on_status" ON "media_imports" ("status");
CREATE UNIQUE INDEX "index_media_imports_on_url" ON "media_imports" ("url");
CREATE TABLE IF NOT EXISTS "settings" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "key" varchar, "value" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_settings_on_key" ON "settings" ("key");
CREATE TABLE IF NOT EXISTS "locations" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar NOT NULL, "irish_name" varchar, "location_type" integer DEFAULT 0 NOT NULL, "dialect_region" integer DEFAULT 0 NOT NULL, "latitude" decimal(10,7), "longitude" decimal(10,7), "parent_id" integer, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE INDEX "index_locations_on_parent_id" ON "locations" ("parent_id");
CREATE INDEX "index_locations_on_name" ON "locations" ("name");
CREATE INDEX "index_locations_on_dialect_region" ON "locations" ("dialect_region");
CREATE VIRTUAL TABLE vec_dictionary_entry_embeddings
USING vec0(
  dictionary_entry_id INTEGER NOT NULL,
  embedding float[1536]
);
CREATE TABLE IF NOT EXISTS "vec_dictionary_entry_embeddings_info" (key text primary key, value any);
CREATE TABLE IF NOT EXISTS "vec_dictionary_entry_embeddings_chunks"(chunk_id INTEGER PRIMARY KEY AUTOINCREMENT,size INTEGER NOT NULL,validity BLOB NOT NULL,rowids BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS "vec_dictionary_entry_embeddings_rowids"(rowid INTEGER PRIMARY KEY AUTOINCREMENT,id,chunk_id INTEGER,chunk_offset INTEGER);
CREATE TABLE IF NOT EXISTS "vec_dictionary_entry_embeddings_vector_chunks00"(rowid PRIMARY KEY,vectors BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS "vec_dictionary_entry_embeddings_metadatachunks00"(rowid PRIMARY KEY, data BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS "voice_recording_locations" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "voice_recording_id" integer NOT NULL, "location_id" integer NOT NULL, "confidence" varchar DEFAULT 'medium', "source" varchar, "context" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_5ad0e601a6"
FOREIGN KEY ("voice_recording_id")
  REFERENCES "voice_recordings" ("id")
, CONSTRAINT "fk_rails_9d6f9aa564"
FOREIGN KEY ("location_id")
  REFERENCES "locations" ("id")
);
CREATE INDEX "index_voice_recording_locations_on_voice_recording_id" ON "voice_recording_locations" ("voice_recording_id");
CREATE INDEX "index_voice_recording_locations_on_location_id" ON "voice_recording_locations" ("location_id");
CREATE UNIQUE INDEX "idx_vr_locations_unique" ON "voice_recording_locations" ("voice_recording_id", "location_id");
CREATE VIRTUAL TABLE fts_dictionary_entries USING fts5 (translation, word_or_phrase, content='dictionary_entries', content_rowid='id', tokenize='porter unicode61')
/* fts_dictionary_entries(translation,word_or_phrase) */;
CREATE TABLE IF NOT EXISTS 'fts_dictionary_entries_data'(id INTEGER PRIMARY KEY, block BLOB);
CREATE TABLE IF NOT EXISTS 'fts_dictionary_entries_idx'(segid, term, pgno, PRIMARY KEY(segid, term)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS 'fts_dictionary_entries_docsize'(id INTEGER PRIMARY KEY, sz BLOB);
CREATE TABLE IF NOT EXISTS 'fts_dictionary_entries_config'(k PRIMARY KEY, v) WITHOUT ROWID;
CREATE VIRTUAL TABLE fts_tags USING fts5 (name, content='tags', content_rowid='id', tokenize='porter unicode61')
/* fts_tags(name) */;
CREATE TABLE IF NOT EXISTS 'fts_tags_data'(id INTEGER PRIMARY KEY, block BLOB);
CREATE TABLE IF NOT EXISTS 'fts_tags_idx'(segid, term, pgno, PRIMARY KEY(segid, term)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS 'fts_tags_docsize'(id INTEGER PRIMARY KEY, sz BLOB);
CREATE TABLE IF NOT EXISTS 'fts_tags_config'(k PRIMARY KEY, v) WITHOUT ROWID;
CREATE VIRTUAL TABLE fts_users USING fts5 (name, content='users', content_rowid='id', tokenize='porter unicode61')
/* fts_users(name) */;
CREATE TABLE IF NOT EXISTS 'fts_users_data'(id INTEGER PRIMARY KEY, block BLOB);
CREATE TABLE IF NOT EXISTS 'fts_users_idx'(segid, term, pgno, PRIMARY KEY(segid, term)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS 'fts_users_docsize'(id INTEGER PRIMARY KEY, sz BLOB);
CREATE TABLE IF NOT EXISTS 'fts_users_config'(k PRIMARY KEY, v) WITHOUT ROWID;
CREATE TRIGGER insert_search AFTER INSERT ON dictionary_entries BEGIN
        INSERT INTO fts_dictionary_entries(rowid, translation, word_or_phrase)
        VALUES (new.id, new.translation, new.word_or_phrase);
      END;
CREATE TRIGGER delete_search AFTER DELETE ON dictionary_entries BEGIN
        INSERT INTO fts_dictionary_entries(fts_dictionary_entries, rowid, translation, word_or_phrase)
        VALUES('delete', old.id, old.translation, old.word_or_phrase);
      END;
CREATE TRIGGER update_search AFTER UPDATE ON dictionary_entries BEGIN
        INSERT INTO fts_dictionary_entries(fts_dictionary_entries, rowid, translation, word_or_phrase)
        VALUES('delete', old.id, old.translation, old.word_or_phrase);
        INSERT INTO fts_dictionary_entries(rowid, translation, word_or_phrase)
        VALUES (new.id, new.translation, new.word_or_phrase);
      END;
CREATE TRIGGER insert_tags_search AFTER INSERT ON tags BEGIN
        INSERT INTO fts_tags(rowid, name) VALUES (new.id, new.name);
      END;
CREATE TRIGGER delete_tags_search AFTER DELETE ON tags BEGIN
        INSERT INTO fts_tags(fts_tags, rowid, name) VALUES('delete', old.id, old.name);
      END;
CREATE TRIGGER update_tags_search AFTER UPDATE ON tags BEGIN
        INSERT INTO fts_tags(fts_tags, rowid, name) VALUES('delete', old.id, old.name);
        INSERT INTO fts_tags(rowid, name) VALUES (new.id, new.name);
      END;
CREATE TABLE IF NOT EXISTS "oauth_applications" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar NOT NULL, "uid" varchar NOT NULL, "secret" varchar NOT NULL, "redirect_uri" text, "scopes" varchar DEFAULT '' NOT NULL, "confidential" boolean DEFAULT 1 NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_oauth_applications_on_uid" ON "oauth_applications" ("uid");
CREATE TABLE IF NOT EXISTS "oauth_access_grants" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "resource_owner_id" integer NOT NULL, "application_id" integer NOT NULL, "token" varchar NOT NULL, "expires_in" integer NOT NULL, "redirect_uri" text NOT NULL, "scopes" varchar DEFAULT '' NOT NULL, "created_at" datetime(6) NOT NULL, "revoked_at" datetime(6), CONSTRAINT "fk_rails_b4b53e07b0"
FOREIGN KEY ("application_id")
  REFERENCES "oauth_applications" ("id")
);
CREATE INDEX "index_oauth_access_grants_on_resource_owner_id" ON "oauth_access_grants" ("resource_owner_id");
CREATE INDEX "index_oauth_access_grants_on_application_id" ON "oauth_access_grants" ("application_id");
CREATE UNIQUE INDEX "index_oauth_access_grants_on_token" ON "oauth_access_grants" ("token");
CREATE TABLE IF NOT EXISTS "oauth_access_tokens" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "resource_owner_id" integer, "application_id" integer NOT NULL, "token" varchar NOT NULL, "refresh_token" varchar, "expires_in" integer, "revoked_at" datetime(6), "created_at" datetime(6) NOT NULL, "scopes" varchar, "previous_refresh_token" varchar DEFAULT '' NOT NULL, CONSTRAINT "fk_rails_ee63f25419"
FOREIGN KEY ("application_id")
  REFERENCES "oauth_applications" ("id")
);
CREATE INDEX "index_oauth_access_tokens_on_resource_owner_id" ON "oauth_access_tokens" ("resource_owner_id");
CREATE INDEX "index_oauth_access_tokens_on_application_id" ON "oauth_access_tokens" ("application_id");
CREATE UNIQUE INDEX "index_oauth_access_tokens_on_token" ON "oauth_access_tokens" ("token");
CREATE UNIQUE INDEX "index_oauth_access_tokens_on_refresh_token" ON "oauth_access_tokens" ("refresh_token");
CREATE TABLE IF NOT EXISTS "questions" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "asker_id" integer NOT NULL, "speaker_id" integer, "status" integer DEFAULT 0 NOT NULL, "sent_at" datetime(6), "answered_at" datetime(6), "question_message_id" varchar, "answer_message_id" varchar, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, "asked_via" varchar DEFAULT 'abairt' NOT NULL, "asker_label" varchar, CONSTRAINT "fk_rails_1d9eac793f"
FOREIGN KEY ("speaker_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_fbda342dc9"
FOREIGN KEY ("asker_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_questions_on_asker_id" ON "questions" ("asker_id");
CREATE INDEX "index_questions_on_speaker_id" ON "questions" ("speaker_id");
CREATE INDEX "index_questions_on_speaker_id_and_status" ON "questions" ("speaker_id", "status");
CREATE UNIQUE INDEX "index_questions_on_answer_message_id" ON "questions" ("answer_message_id");
CREATE TABLE IF NOT EXISTS "voice_recordings" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "title" varchar, "description" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, "peaks" json, "user_id" integer NOT NULL, "transcription" text, "transcription_en" text, "dictionary_entries_count" integer DEFAULT 0 NOT NULL, "duration_seconds" float DEFAULT 0.0 NOT NULL, "diarization_data" json, "diarization_status" varchar, "import_status" varchar, "location_id" integer, "metadata_analysis" json, "claimed_by_id" integer, "claimed_at" datetime(6), CONSTRAINT "fk_rails_91ca04707d"
FOREIGN KEY ("user_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_dd195e7bf7"
FOREIGN KEY ("claimed_by_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_voice_recordings_on_user_id" ON "voice_recordings" ("user_id");
CREATE INDEX "index_voice_recordings_on_diarization_status" ON "voice_recordings" ("diarization_status");
CREATE INDEX "index_voice_recordings_on_location_id" ON "voice_recordings" ("location_id");
CREATE INDEX "index_voice_recordings_on_claimed_by_id" ON "voice_recordings" ("claimed_by_id");
CREATE TABLE IF NOT EXISTS "segment_prompts" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "dictionary_entry_id" integer NOT NULL, "speaker_id" integer NOT NULL, "status" integer DEFAULT 0 NOT NULL, "sent_at" datetime(6), "answered_at" datetime(6), "message_id" varchar, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_a44936850a"
FOREIGN KEY ("dictionary_entry_id")
  REFERENCES "dictionary_entries" ("id")
, CONSTRAINT "fk_rails_c982c94e45"
FOREIGN KEY ("speaker_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_segment_prompts_on_dictionary_entry_id" ON "segment_prompts" ("dictionary_entry_id");
CREATE INDEX "index_segment_prompts_on_speaker_id" ON "segment_prompts" ("speaker_id");
CREATE INDEX "index_segment_prompts_on_speaker_id_and_status" ON "segment_prompts" ("speaker_id", "status");
CREATE UNIQUE INDEX "index_segment_prompts_on_message_id" ON "segment_prompts" ("message_id");
CREATE TABLE IF NOT EXISTS "flipper_features" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "key" varchar NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_flipper_features_on_key" ON "flipper_features" ("key");
CREATE TABLE IF NOT EXISTS "flipper_gates" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "feature_key" varchar NOT NULL, "key" varchar NOT NULL, "value" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_flipper_gates_on_feature_key_and_key_and_value" ON "flipper_gates" ("feature_key", "key", "value");
CREATE TABLE IF NOT EXISTS "asr_hypotheses" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "dictionary_entry_id" integer NOT NULL, "provider" varchar NOT NULL, "model" varchar, "text" text NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_12f3122cfe"
FOREIGN KEY ("dictionary_entry_id")
  REFERENCES "dictionary_entries" ("id")
);
CREATE INDEX "index_asr_hypotheses_on_dictionary_entry_id" ON "asr_hypotheses" ("dictionary_entry_id");
CREATE INDEX "index_asr_hypotheses_on_dictionary_entry_id_and_provider" ON "asr_hypotheses" ("dictionary_entry_id", "provider");
CREATE TABLE IF NOT EXISTS "asr_eval_sets" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "name" varchar NOT NULL, "version" integer DEFAULT 1 NOT NULL, "frozen_at" datetime(6) NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE UNIQUE INDEX "index_asr_eval_sets_on_name_and_version" ON "asr_eval_sets" ("name", "version");
CREATE TABLE IF NOT EXISTS "asr_eval_set_entries" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "asr_eval_set_id" integer NOT NULL, "dictionary_entry_id" integer NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_5c83f67443"
FOREIGN KEY ("asr_eval_set_id")
  REFERENCES "asr_eval_sets" ("id")
, CONSTRAINT "fk_rails_77562970e4"
FOREIGN KEY ("dictionary_entry_id")
  REFERENCES "dictionary_entries" ("id")
);
CREATE INDEX "index_asr_eval_set_entries_on_asr_eval_set_id" ON "asr_eval_set_entries" ("asr_eval_set_id");
CREATE INDEX "index_asr_eval_set_entries_on_dictionary_entry_id" ON "asr_eval_set_entries" ("dictionary_entry_id");
CREATE UNIQUE INDEX "index_asr_eval_set_entries_uniqueness" ON "asr_eval_set_entries" ("asr_eval_set_id", "dictionary_entry_id");
CREATE TABLE IF NOT EXISTS "asr_eval_runs" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "asr_eval_set_id" integer NOT NULL, "provider" varchar NOT NULL, "entries_scored" integer DEFAULT 0 NOT NULL, "results" json DEFAULT '{}' NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_059946163c"
FOREIGN KEY ("asr_eval_set_id")
  REFERENCES "asr_eval_sets" ("id")
);
CREATE INDEX "index_asr_eval_runs_on_asr_eval_set_id" ON "asr_eval_runs" ("asr_eval_set_id");
CREATE TABLE IF NOT EXISTS "users" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "email" varchar(255), "name" varchar(255), "created_at" datetime NOT NULL, "updated_at" datetime NOT NULL, "confirmed" boolean DEFAULT FALSE NOT NULL, "lat_lang" varchar, "role" integer DEFAULT 0 NOT NULL, "voice" integer DEFAULT 0 NOT NULL, "dialect" integer DEFAULT 0 NOT NULL, "login_token" varchar, "about" text, "address" varchar, "ability" integer DEFAULT 0 NOT NULL, "api_token" varchar, "location_id" integer, "phone_number" varchar, "answers_questions" boolean DEFAULT FALSE NOT NULL, "password_digest" varchar, "remember_token" varchar, "telegram_chat_id" varchar, "telegram_invite_token" varchar);
CREATE UNIQUE INDEX "index_users_on_api_token" ON "users" ("api_token");
CREATE INDEX "index_users_on_location_id" ON "users" ("location_id");
CREATE UNIQUE INDEX "index_users_on_phone_number" ON "users" ("phone_number");
CREATE UNIQUE INDEX "index_users_on_remember_token" ON "users" ("remember_token");
CREATE UNIQUE INDEX "index_users_on_telegram_chat_id" ON "users" ("telegram_chat_id");
CREATE UNIQUE INDEX "index_users_on_telegram_invite_token" ON "users" ("telegram_invite_token");
CREATE TRIGGER insert_users_search AFTER INSERT ON users BEGIN
  INSERT INTO fts_users(rowid, name) VALUES (new.id, new.name);
END;
CREATE TRIGGER delete_users_search AFTER DELETE ON users BEGIN
  INSERT INTO fts_users(fts_users, rowid, name) VALUES('delete', old.id, old.name);
END;
CREATE TRIGGER update_users_search AFTER UPDATE ON users BEGIN
  INSERT INTO fts_users(fts_users, rowid, name) VALUES('delete', old.id, old.name);
  INSERT INTO fts_users(rowid, name) VALUES (new.id, new.name);
END;
CREATE TABLE IF NOT EXISTS "transcription_runs" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "voice_recording_id" integer NOT NULL, "requested_by_id" integer NOT NULL, "fotheidil_video_id" varchar, "status" integer DEFAULT 0 NOT NULL, "segments" json DEFAULT '[]' NOT NULL, "error" text, "started_at" datetime(6), "finished_at" datetime(6), "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, "unheard_entry_ids" json DEFAULT '[]' NOT NULL, "source" integer DEFAULT 0 NOT NULL, CONSTRAINT "fk_rails_6f30324a69"
FOREIGN KEY ("voice_recording_id")
  REFERENCES "voice_recordings" ("id")
, CONSTRAINT "fk_rails_ad230eef0c"
FOREIGN KEY ("requested_by_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_transcription_runs_on_voice_recording_id" ON "transcription_runs" ("voice_recording_id");
CREATE INDEX "index_transcription_runs_on_requested_by_id" ON "transcription_runs" ("requested_by_id");
CREATE UNIQUE INDEX "index_transcription_runs_on_fotheidil_video_id" ON "transcription_runs" ("fotheidil_video_id");
CREATE TABLE IF NOT EXISTS "transcription_candidates" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "transcription_run_id" integer NOT NULL, "dictionary_entry_id" integer, "kind" integer DEFAULT 0 NOT NULL, "region_start" decimal NOT NULL, "region_end" decimal NOT NULL, "region_id" varchar, "speaker_label" varchar, "word_or_phrase" text NOT NULL, "status" integer DEFAULT 0 NOT NULL, "resolved_by_id" integer, "resolved_at" datetime(6), "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, "translation_at_acceptance" text, "review_note" text, "previous_region_start" decimal, "previous_region_end" decimal, "evidence" text, "previous_media_blob_id" integer, "media_blob_id" integer, "reverted_by_id" integer, "reverted_at" datetime(6), "retained_entry_id" integer, "entry_snapshot" json, "retained_entry_snapshot" json, "resolved_via" varchar, CONSTRAINT "fk_rails_cca9f190a2"
FOREIGN KEY ("media_blob_id")
  REFERENCES "active_storage_blobs" ("id")
 ON DELETE SET NULL, CONSTRAINT "fk_rails_e54215f0c6"
FOREIGN KEY ("resolved_by_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_b93afde71b"
FOREIGN KEY ("dictionary_entry_id")
  REFERENCES "dictionary_entries" ("id")
, CONSTRAINT "fk_rails_78bc00d373"
FOREIGN KEY ("transcription_run_id")
  REFERENCES "transcription_runs" ("id")
, CONSTRAINT "fk_rails_fa42402e54"
FOREIGN KEY ("previous_media_blob_id")
  REFERENCES "active_storage_blobs" ("id")
 ON DELETE SET NULL, CONSTRAINT "fk_rails_961a2db27b"
FOREIGN KEY ("reverted_by_id")
  REFERENCES "users" ("id")
, CONSTRAINT "fk_rails_7b03f1fefd"
FOREIGN KEY ("retained_entry_id")
  REFERENCES "dictionary_entries" ("id")
);
CREATE INDEX "index_transcription_candidates_on_dictionary_entry_id" ON "transcription_candidates" ("dictionary_entry_id");
CREATE INDEX "index_transcription_candidates_on_resolved_by_id" ON "transcription_candidates" ("resolved_by_id");
CREATE UNIQUE INDEX "index_transcription_candidates_on_run_entry_and_kind" ON "transcription_candidates" ("transcription_run_id", "dictionary_entry_id", "kind");
CREATE INDEX "index_transcription_candidates_on_previous_media_blob_id" ON "transcription_candidates" ("previous_media_blob_id");
CREATE INDEX "index_transcription_candidates_on_media_blob_id" ON "transcription_candidates" ("media_blob_id");
CREATE INDEX "index_transcription_candidates_on_reverted_by_id" ON "transcription_candidates" ("reverted_by_id");
CREATE INDEX "index_transcription_candidates_on_retained_entry_id" ON "transcription_candidates" ("retained_entry_id");
CREATE TABLE IF NOT EXISTS "backup_checks" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "kind" varchar NOT NULL, "database_name" varchar NOT NULL, "ok" boolean NOT NULL, "details" text, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL);
CREATE INDEX "index_backup_checks_on_kind_and_created_at" ON "backup_checks" ("kind", "created_at");
CREATE TABLE IF NOT EXISTS "waveforms" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "voice_recording_id" integer NOT NULL, "samples_per_second" integer NOT NULL, "data" json NOT NULL, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_2a99bd53bf"
FOREIGN KEY ("voice_recording_id")
  REFERENCES "voice_recordings" ("id")
);
CREATE UNIQUE INDEX "index_waveforms_on_voice_recording_id" ON "waveforms" ("voice_recording_id");
CREATE TABLE IF NOT EXISTS "entry_notes" ("id" integer PRIMARY KEY AUTOINCREMENT NOT NULL, "dictionary_entry_id" integer NOT NULL, "user_id" integer NOT NULL, "body" text NOT NULL, "via" varchar, "created_at" datetime(6) NOT NULL, "updated_at" datetime(6) NOT NULL, CONSTRAINT "fk_rails_20293ac2bd"
FOREIGN KEY ("dictionary_entry_id")
  REFERENCES "dictionary_entries" ("id")
, CONSTRAINT "fk_rails_ce4e8dab70"
FOREIGN KEY ("user_id")
  REFERENCES "users" ("id")
);
CREATE INDEX "index_entry_notes_on_dictionary_entry_id" ON "entry_notes" ("dictionary_entry_id");
CREATE INDEX "index_entry_notes_on_user_id" ON "entry_notes" ("user_id");
CREATE INDEX "index_dictionary_entries_on_speaker_id_and_voice_recording_id" ON "dictionary_entries" ("speaker_id", "voice_recording_id");
CREATE INDEX "index_voice_recordings_on_created_at" ON "voice_recordings" ("created_at");
CREATE INDEX "index_transcription_candidates_on_status_and_resolved_at" ON "transcription_candidates" ("status", "resolved_at");
INSERT INTO "schema_migrations" (version) VALUES
('20270102090000'),
('20261231090000'),
('20261230100000'),
('20261230090000'),
('20261224120000'),
('20261224090000'),
('20261212090000'),
('20261210230000'),
('20261210090000'),
('20261209090000'),
('20261208090000'),
('20261207120000'),
('20261206100000'),
('20261206090000'),
('20261205090000'),
('20261202090000'),
('20261124090000'),
('20261123222228'),
('20261123180000'),
('20261123090100'),
('20261123090000'),
('20261122230000'),
('20261122200000'),
('20261122150000'),
('20261122120000'),
('20261119120000'),
('20261118230000'),
('20261116090000'),
('20261115180000'),
('20261115150100'),
('20261115150000'),
('20261115120000'),
('20261115090000'),
('20261114120000'),
('20261114090000'),
('20261112145040'),
('20261030120000'),
('20261026120000'),
('20261022000000'),
('20261018000000'),
('20261017000000'),
('20261015190000'),
('20261015180000'),
('20261014230000'),
('20261013120000'),
('20261011120000'),
('20260914120001'),
('20260914120000'),
('20260704000001'),
('20260331213148'),
('20260322233134'),
('20260320000000'),
('20260218000002'),
('20260218000001'),
('20251226142218'),
('20251226142210'),
('20251226142159'),
('20251111235455'),
('20251004091850'),
('20250926144748'),
('20250914093447'),
('20250830155023'),
('20250705152641'),
('20250613220803'),
('20250317123416'),
('20250202125612'),
('20250116000000'),
('20240606222923'),
('20240606214028'),
('20240603152657'),
('20240217154311'),
('20240124220629'),
('20240124220554'),
('20240124220552'),
('20240124220550'),
('20240121184454'),
('20240121165811'),
('20240121150952'),
('20240121150633'),
('20240110001142'),
('20231124073827'),
('20231124072402'),
('20231120132429'),
('20231117183654'),
('20231019201218'),
('20231019184955'),
('20231018101336'),
('20231018101326'),
('20231018101303'),
('20231018094753'),
('20231018094006'),
('20231018093109'),
('20230819224320'),
('20230610165707'),
('20230610165706'),
('20230610165705'),
('20230607103341'),
('20230602173347'),
('20230521083532'),
('20230520230902'),
('20230520225609'),
('20230520225514'),
('20230513192136'),
('20230513191223'),
('20230513191222'),
('20230507214107'),
('20230507101133'),
('20230505221350'),
('20230505221343'),
('20230504215105'),
('20230504214031'),
('20230504202847'),
('20230504195104'),
('20230504194720'),
('20220813144613'),
('20220806112054'),
('20211124121026'),
('20211124121018'),
('20211115211538'),
('20211115211537'),
('20211115211536'),
('20211115211535'),
('20211115211534'),
('20211115211533'),
('20211115211532'),
('20211104180311'),
('20211104165849'),
('20211103171821'),
('20211017103800'),
('20211017103718'),
('20210430225908'),
('20210430214138'),
('20210411102011'),
('20210405125825'),
('20210404211139'),
('20210403122717'),
('20210330071423'),
('20210330061411'),
('20210329175108'),
('20210329172250'),
('20210328154827'),
('20210221153458'),
('20210221153422'),
('20210221145044'),
('20210221115334'),
('20210210175509'),
('20210210153031');

