CREATE TABLE "agreement_resolver_hours" (
	"agreement_id" text NOT NULL,
	"hour_start" bigint NOT NULL,
	CONSTRAINT "agreement_resolver_hours_agreement_id_hour_start_pk" PRIMARY KEY("agreement_id","hour_start")
);
--> statement-breakpoint
ALTER TABLE "agreement_weekly_reports" ADD COLUMN "observed_hours" integer;--> statement-breakpoint
ALTER TABLE "agreement_resolver_hours" ADD CONSTRAINT "agreement_resolver_hours_agreement_id_agreement_reporting_sources_agreement_id_fk" FOREIGN KEY ("agreement_id") REFERENCES "public"."agreement_reporting_sources"("agreement_id") ON DELETE cascade ON UPDATE no action;