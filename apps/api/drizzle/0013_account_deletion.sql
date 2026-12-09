CREATE TABLE "deleted_reading_identities" (
	"digest" text PRIMARY KEY NOT NULL
);
--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "native_email_identity" boolean DEFAULT false NOT NULL;