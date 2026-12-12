-- "Last activity" on the accounts page is the last time the account signed in,
-- which is the only activity the site records without a write per request.
--
-- `last_seen_at` is written by the sign-in route after the password proves the
-- account's owner and the state lets it in; an account that has never signed in
-- since this column arrived has no date, and the moderation page falls back to
-- `created_at`.
ALTER TABLE "users" ADD COLUMN "last_seen_at" TEXT;
