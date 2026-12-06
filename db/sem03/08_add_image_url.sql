-- =============================================================
-- Smart DB — Migration: add image_url to cards
-- Run once after the initial schema is in place.
-- =============================================================

ALTER TABLE cards
    ADD COLUMN IF NOT EXISTS image_url TEXT;