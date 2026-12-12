-- An account now has a state, a birthday and a confirmed address.
--
-- `state' is what tells a new account from an active one and an active one
-- from a suspended one: registration writes 'pending', the link in the mail
-- makes it 'active', and a moderator will be able to say 'suspended' or
-- 'closed'.  The CHECK is here as well as in the forms because the column is
-- what every page and every sign-in reads: a word nobody offers must never
-- reach a row, and the database is the last place that can say so.
--
-- `created_at' is when the row appeared.  Rows that existed before this
-- migration have no such date and it is left empty: the day this file ran is
-- not the day anybody signed up, and a date nobody knows is worse than none.
--
-- `verified_at' is empty for an account that has not confirmed its address,
-- and it is filled here for every row that exists, because those accounts were
-- made by a maintainer who already knows the person or the address: they are
-- active and they are confirmed, and nothing that reads a state may lock them
-- out.  `created_at' is left empty for them for the reason above.
--
-- The unique index is on the address trimmed and folded, which is the
-- expression `get-user-by-email' compares against: an address is one address
-- whatever case and whatever spaces came along with it, and two accounts that
-- differ only in those are two accounts one of which can never sign in (the
-- lookup answers with the first row).  `maak migrate' lists the addresses more
-- than one account uses, and refuses to apply this file while there are any:
-- which of two accounts to keep is a person's decision, not a migration's.
--
-- `username' is not made unique, on purpose: an account is named by its
-- address, and two people called "joe" are two people.  Nothing in the site
-- looks an account up by name.

ALTER TABLE "users" ADD COLUMN "state" TEXT NOT NULL DEFAULT 'active' CHECK ("state" IN ('pending', 'active', 'suspended', 'closed'));

ALTER TABLE "users" ADD COLUMN "created_at" TEXT;

ALTER TABLE "users" ADD COLUMN "verified_at" TEXT;

UPDATE "users" SET "state" = 'active', "verified_at" = strftime('%s','now');

CREATE UNIQUE INDEX "users_email_nocase" ON "users" (lower(trim("email")));
