-- Période décrite par le droit (date d'achat) et délai de grâce, séparé de la fin payée.
-- Colonnes facultatives : les droits déjà enregistrés restent valables et se complètent
-- à la première information reçue d'Apple.
ALTER TABLE "entitlements"
  ADD COLUMN "purchased_at" TIMESTAMPTZ(3),
  ADD COLUMN "grace_expires_at" TIMESTAMPTZ(3),
  ADD COLUMN "grace_signed_at" TIMESTAMPTZ(3);
