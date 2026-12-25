-- CreateSchema
CREATE SCHEMA IF NOT EXISTS "public";

-- CreateEnum
CREATE TYPE "EpisodeAccess" AS ENUM ('free', 'premium');

-- CreateEnum
CREATE TYPE "StoreEnvironment" AS ENUM ('Sandbox', 'Production');

-- CreateTable
CREATE TABLE "episodes" (
    "id" VARCHAR(8) NOT NULL,
    "number" INTEGER NOT NULL,
    "family" VARCHAR(32) NOT NULL,
    "theme" VARCHAR(120) NOT NULL,
    "title" VARCHAR(120),
    "notion" VARCHAR(240) NOT NULL,
    "pitch" TEXT NOT NULL,
    "activity" JSONB NOT NULL,
    "song" VARCHAR(120),
    "access" "EpisodeAccess" NOT NULL,
    "duration_seconds" INTEGER NOT NULL,
    "video_url" TEXT,
    "published" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL,

    CONSTRAINT "episodes_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "episode_interactions" (
    "episode_id" VARCHAR(8) NOT NULL,
    "touch_pauses" JSONB NOT NULL,
    "updated_at" TIMESTAMPTZ(3) NOT NULL,

    CONSTRAINT "episode_interactions_pkey" PRIMARY KEY ("episode_id")
);

-- CreateTable
CREATE TABLE "entitlements" (
    "original_transaction_id" VARCHAR(64) NOT NULL,
    "product_id" VARCHAR(120) NOT NULL,
    "environment" "StoreEnvironment" NOT NULL,
    "expires_at" TIMESTAMPTZ(3),
    "revoked_at" TIMESTAMPTZ(3),
    "last_signed_at" TIMESTAMPTZ(3) NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL,

    CONSTRAINT "entitlements_pkey" PRIMARY KEY ("original_transaction_id")
);

-- CreateTable
CREATE TABLE "processed_app_store_notifications" (
    "notification_uuid" UUID NOT NULL,
    "type" VARCHAR(64) NOT NULL,
    "processed_at" TIMESTAMPTZ(3) NOT NULL,

    CONSTRAINT "processed_app_store_notifications_pkey" PRIMARY KEY ("notification_uuid")
);

-- CreateIndex
CREATE UNIQUE INDEX "episodes_number_key" ON "episodes"("number");

-- CreateIndex
CREATE INDEX "episodes_published_number_idx" ON "episodes"("published", "number");

-- CreateIndex
CREATE INDEX "processed_app_store_notifications_processed_at_idx" ON "processed_app_store_notifications"("processed_at");

-- AddForeignKey
ALTER TABLE "episode_interactions" ADD CONSTRAINT "episode_interactions_episode_id_fkey" FOREIGN KEY ("episode_id") REFERENCES "episodes"("id") ON DELETE CASCADE ON UPDATE CASCADE;


-- Garde-fous en base, en plus des règles du domaine : aucune écriture directe
-- (script, console SQL) ne peut créer un épisode ou un droit incohérent.
ALTER TABLE "episodes"
  ADD CONSTRAINT "episodes_id_format" CHECK ("id" ~ '^ep[0-9]{2,3}$'),
  ADD CONSTRAINT "episodes_number_positive" CHECK ("number" >= 1),
  ADD CONSTRAINT "episodes_family_known" CHECK ("family" IN ('couleurs', 'formes', 'chiffres', 'emotions', 'routines', 'lettres', 'corps')),
  ADD CONSTRAINT "episodes_duration_range" CHECK ("duration_seconds" BETWEEN 1 AND 1200),
  ADD CONSTRAINT "episodes_video_https" CHECK ("video_url" IS NULL OR "video_url" LIKE 'https://%'),
  ADD CONSTRAINT "episodes_activity_object" CHECK (jsonb_typeof("activity") = 'object');

ALTER TABLE "episode_interactions"
  ADD CONSTRAINT "episode_interactions_array" CHECK (jsonb_typeof("touch_pauses") = 'array');
