ALTER TABLE "account_agreements" ADD COLUMN "owner_gap_at" bigint;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "partner_gap_at" bigint;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "gap_device" text;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "gap_seen_at" bigint;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "gap_status" text;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "gap_notice" text;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD COLUMN "gap_notice_at" bigint;--> statement-breakpoint
ALTER TABLE "devices" ADD COLUMN "protection_digest" text;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD CONSTRAINT "account_agreements_gap_device_devices_id_fk" FOREIGN KEY ("gap_device") REFERENCES "public"."devices"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "devices" ADD CONSTRAINT "devices_protection_digest_unique" UNIQUE("protection_digest");