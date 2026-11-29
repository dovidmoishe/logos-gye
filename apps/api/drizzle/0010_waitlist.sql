CREATE TABLE "waitlist" (
  "email" text PRIMARY KEY,
  "joined_at" timestamptz NOT NULL DEFAULT now()
);
