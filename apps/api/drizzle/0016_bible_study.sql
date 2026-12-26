CREATE TABLE "reading_plan_days" (
	"user_id" uuid NOT NULL,
	"plan_id" varchar(64) NOT NULL,
	"day" integer NOT NULL,
	"completed_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "reading_plan_days_user_id_plan_id_day_pk" PRIMARY KEY("user_id","plan_id","day")
);
--> statement-breakpoint
CREATE TABLE "reading_plan_enrollments" (
	"user_id" uuid NOT NULL,
	"plan_id" varchar(64) NOT NULL,
	"started_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "reading_plan_enrollments_user_id_plan_id_pk" PRIMARY KEY("user_id","plan_id")
);
--> statement-breakpoint
CREATE TABLE "verse_annotations" (
	"user_id" uuid NOT NULL,
	"verse_id" uuid NOT NULL,
	"color" varchar(16),
	"note" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "verse_annotations_user_id_verse_id_pk" PRIMARY KEY("user_id","verse_id")
);
--> statement-breakpoint
ALTER TABLE "reading_plan_days" ADD CONSTRAINT "reading_plan_days_user_id_plan_id_reading_plan_enrollments_user_id_plan_id_fk" FOREIGN KEY ("user_id","plan_id") REFERENCES "public"."reading_plan_enrollments"("user_id","plan_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "reading_plan_enrollments" ADD CONSTRAINT "reading_plan_enrollments_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "verse_annotations" ADD CONSTRAINT "verse_annotations_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "verse_annotations" ADD CONSTRAINT "verse_annotations_verse_id_bible_verses_id_fk" FOREIGN KEY ("verse_id") REFERENCES "public"."bible_verses"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "verse_annotations_user_updated_idx" ON "verse_annotations" USING btree ("user_id","updated_at");--> statement-breakpoint
CREATE INDEX "bible_verses_text_search_idx" ON "bible_verses" USING gin (to_tsvector('english', "text"));