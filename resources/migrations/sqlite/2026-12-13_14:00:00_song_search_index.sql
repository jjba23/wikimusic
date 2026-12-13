-- Full-text search over a song.
--
-- A reader looks for a song by what they remember of it, and what they
-- remember is as often a line of its lyrics or a chord of its tab as its name.
-- `song_search' is SQLite's own full-text index over those words -- FTS5, the
-- module the deployment's library carries -- so a search is the database's own
-- ranked query, with no second service and no second file.
--
-- One row is one song: its name, its description, and the words of every tab
-- it has -- the legend and the tab text of each `song_contents' row, joined
-- with a space.  The index's rowid is the song's own rowid, which is what lets
-- a hit be joined back to the song it answers with.
--
-- The index is kept in step by the database itself, with one trigger per write
-- that can change a song's words.  A trigger fires inside the statement that
-- wrote the row, so the index and the rows it describes cannot disagree for as
-- long as it takes a page to reload -- they cannot disagree at all.
--
-- The update triggers name the columns they watch.  That is not a detail:
-- `songs' has its `views' bumped on every song page a reader opens, and a
-- trigger on every update would rebuild that song's words -- the whole tab
-- text included -- on every view.  Naming `display_name' and `description' is
-- what keeps a view a view, and the same holds for a tab whose visibility is
-- moderated rather than rewritten.

CREATE VIRTUAL TABLE IF NOT EXISTS "song_search" USING fts5(
	"identifier" UNINDEXED,
	"display_name",
	"description",
	"lyrics",
	tokenize = 'unicode61 remove_diacritics 2'
);

-- A deployment that already holds songs gets its index filled from them, so a
-- search answers the same before and after this migration.
INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
SELECT s."rowid",
       s."identifier",
       s."display_name",
       coalesce(s."description", ''),
       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
                 FROM "song_contents" c
                 WHERE c."song_identifier" = s."identifier"), '')
FROM "songs" s;

-- ====== A song's own words ======

CREATE TRIGGER IF NOT EXISTS "song_search_songs_ai"
AFTER INSERT ON "songs" BEGIN
	INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
	SELECT s."rowid",
	       s."identifier",
	       s."display_name",
	       coalesce(s."description", ''),
	       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
	                 FROM "song_contents" c
	                 WHERE c."song_identifier" = s."identifier"), '')
	FROM "songs" s
	WHERE s."rowid" = NEW."rowid";
END;

CREATE TRIGGER IF NOT EXISTS "song_search_songs_au"
AFTER UPDATE OF "display_name", "description" ON "songs" BEGIN
	DELETE FROM "song_search" WHERE "rowid" = OLD."rowid";
	INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
	SELECT s."rowid",
	       s."identifier",
	       s."display_name",
	       coalesce(s."description", ''),
	       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
	                 FROM "song_contents" c
	                 WHERE c."song_identifier" = s."identifier"), '')
	FROM "songs" s
	WHERE s."rowid" = NEW."rowid";
END;

CREATE TRIGGER IF NOT EXISTS "song_search_songs_ad"
AFTER DELETE ON "songs" BEGIN
	DELETE FROM "song_search" WHERE "rowid" = OLD."rowid";
END;

-- ====== The words of a tab ======

CREATE TRIGGER IF NOT EXISTS "song_search_contents_ai"
AFTER INSERT ON "song_contents" BEGIN
	DELETE FROM "song_search"
	WHERE "rowid" IN (SELECT "rowid" FROM "songs" WHERE "identifier" = NEW."song_identifier");
	INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
	SELECT s."rowid",
	       s."identifier",
	       s."display_name",
	       coalesce(s."description", ''),
	       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
	                 FROM "song_contents" c
	                 WHERE c."song_identifier" = s."identifier"), '')
	FROM "songs" s
	WHERE s."identifier" = NEW."song_identifier";
END;

CREATE TRIGGER IF NOT EXISTS "song_search_contents_au"
AFTER UPDATE OF "ascii_legend", "ascii_contents", "song_identifier" ON "song_contents" BEGIN
	DELETE FROM "song_search"
	WHERE "rowid" IN (SELECT "rowid" FROM "songs"
	                  WHERE "identifier" IN (OLD."song_identifier", NEW."song_identifier"));
	INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
	SELECT s."rowid",
	       s."identifier",
	       s."display_name",
	       coalesce(s."description", ''),
	       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
	                 FROM "song_contents" c
	                 WHERE c."song_identifier" = s."identifier"), '')
	FROM "songs" s
	WHERE s."identifier" IN (OLD."song_identifier", NEW."song_identifier");
END;

CREATE TRIGGER IF NOT EXISTS "song_search_contents_ad"
AFTER DELETE ON "song_contents" BEGIN
	DELETE FROM "song_search"
	WHERE "rowid" IN (SELECT "rowid" FROM "songs" WHERE "identifier" = OLD."song_identifier");
	INSERT INTO "song_search" ("rowid", "identifier", "display_name", "description", "lyrics")
	SELECT s."rowid",
	       s."identifier",
	       s."display_name",
	       coalesce(s."description", ''),
	       coalesce((SELECT group_concat(coalesce(c."ascii_legend", '') || ' ' || coalesce(c."ascii_contents", ''), ' ')
	                 FROM "song_contents" c
	                 WHERE c."song_identifier" = s."identifier"), '')
	FROM "songs" s
	WHERE s."identifier" = OLD."song_identifier";
END;
