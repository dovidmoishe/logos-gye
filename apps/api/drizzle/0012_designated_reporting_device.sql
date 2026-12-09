ALTER TABLE "account_agreements" ADD COLUMN "reporting_device" text;--> statement-breakpoint
ALTER TABLE "account_agreements" ADD CONSTRAINT "account_agreements_reporting_device_devices_id_fk" FOREIGN KEY ("reporting_device") REFERENCES "public"."devices"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
UPDATE "account_agreements" SET "owner_gap_at" = null, "partner_gap_at" = null,
  "gap_device" = null, "gap_seen_at" = null, "gap_status" = null, "gap_notice" = null, "gap_notice_at" = null,
  "owner_alerts_at" = null, "partner_alerts_at" = null, "last_alert_at" = null
WHERE "reporting_device" IS NULL;--> statement-breakpoint
DELETE FROM "partner_mail" WHERE "agreement_id" IN
  (SELECT "id" FROM "account_agreements" WHERE "reporting_device" IS NULL);
