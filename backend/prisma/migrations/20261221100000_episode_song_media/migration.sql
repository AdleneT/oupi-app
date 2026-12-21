-- AlterTable
ALTER TABLE "episodes" ADD COLUMN     "song_audio" TEXT,
ADD COLUMN     "song_cover" TEXT,
ADD COLUMN     "song_seconds" INTEGER;


-- Mêmes garde-fous que dans le domaine : pas de média sans titre de chanson, durée bornée,
-- et fichier embarqué (assets/…, sans « .. ») ou URL https.
ALTER TABLE "episodes"
  ADD CONSTRAINT "episodes_song_media_titled" CHECK (
    "song" IS NOT NULL OR ("song_seconds" IS NULL AND "song_audio" IS NULL AND "song_cover" IS NULL)
  ),
  ADD CONSTRAINT "episodes_song_seconds_range" CHECK ("song_seconds" BETWEEN 1 AND 600),
  ADD CONSTRAINT "episodes_song_audio_source" CHECK (
    "song_audio" LIKE 'https://%'
    OR ("song_audio" ~ '^assets(/[A-Za-z0-9_-][A-Za-z0-9._-]*)+$' AND "song_audio" NOT LIKE '%..%')
  ),
  ADD CONSTRAINT "episodes_song_cover_source" CHECK (
    "song_cover" LIKE 'https://%'
    OR ("song_cover" ~ '^assets(/[A-Za-z0-9_-][A-Za-z0-9._-]*)+$' AND "song_cover" NOT LIKE '%..%')
  );
