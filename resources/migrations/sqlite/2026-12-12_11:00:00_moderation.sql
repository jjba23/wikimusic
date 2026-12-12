-- Moderation needs three things the schema did not have: a reason an account
-- was put on hold, a place to keep a reader's report of a comment, and a
-- written-down meaning for the visibility numbers the tables already carry.
--
-- `visibility_status' stays 0 for a row a reader may see and becomes 1 for a
-- row a moderator has hidden.  Every read path that shows a comment filters on
-- 0; the moderation page reads both.  A hidden row is kept, not deleted, so it
-- can be restored, and `approved_by' records the moderator who last decided.
--
-- `suspension_reason' is what the account is told the next time it tries to
-- sign in, so a hold is an answer rather than a silent refusal.  It is empty
-- for an account that is not suspended, and a restore clears it.
--
-- A report is one reader's word about one comment: `reporter' is the account's
-- identifier when there is a session, and `anonymous:<address>' when there is
-- not.  The primary key is the three of them, so a reader cannot report the
-- same comment twice by sending the form again.  The row holds no foreign key:
-- a comment lives in one of four tables, and this table names the pair rather
-- than choosing a table per row.
ALTER TABLE "users" ADD COLUMN "suspension_reason" TEXT;

CREATE TABLE IF NOT EXISTS "comment_reports" (
	"entity"	TEXT NOT NULL,
	"comment_identifier"	TEXT NOT NULL,
	"reporter"	TEXT NOT NULL,
	"reason"	TEXT,
	"created_at"	TEXT NOT NULL,
	PRIMARY KEY("entity", "comment_identifier", "reporter")
);
