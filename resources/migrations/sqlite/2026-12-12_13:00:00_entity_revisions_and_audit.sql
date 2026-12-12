-- Revision history and an audit log.
--
-- `entity_revisions' keeps every version of a page as it was written: the
-- snapshot is the row as JSON, `entity' says which kind of page it is, and
-- `revision_number' counts from 1 for each page.  A revision is written after
-- the create and after every edit, so the newest revision is the current row
-- and the older ones are what a reader can open from the history page.  The
-- row is kept when the page is deleted, so the last version is not lost with
-- it; the audit log records that the page went.
--
-- `audit_log' is one line per action: who did what to which row, when.  It is
-- written for an entity create, edit or delete and for every moderation
-- decision, so an operator can answer "who changed this?" without reading the
-- server's stream.
CREATE TABLE IF NOT EXISTS "entity_revisions" (
	"identifier"	TEXT NOT NULL,
	"entity"	TEXT NOT NULL,
	"entity_identifier"	TEXT NOT NULL,
	"revision_number"	INTEGER NOT NULL,
	"snapshot"	TEXT NOT NULL,
	"created_by"	TEXT,
	"created_at"	TEXT NOT NULL,
	PRIMARY KEY("identifier"),
	UNIQUE("entity", "entity_identifier", "revision_number")
);

CREATE INDEX IF NOT EXISTS "entity_revisions_entity_idx" ON "entity_revisions" ("entity", "entity_identifier");

CREATE TABLE IF NOT EXISTS "audit_log" (
	"identifier"	TEXT NOT NULL,
	"actor"	TEXT,
	"action"	TEXT NOT NULL,
	"entity"	TEXT NOT NULL,
	"entity_identifier"	TEXT NOT NULL,
	"detail"	TEXT,
	"created_at"	TEXT NOT NULL,
	PRIMARY KEY("identifier")
);

CREATE INDEX IF NOT EXISTS "audit_log_created_at_idx" ON "audit_log" ("created_at");
