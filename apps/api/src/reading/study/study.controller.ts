import {
  BadRequestException, Body, Controller, Delete, Get, HttpCode, NotFoundException, Param, ParseIntPipe,
  ParseUUIDPipe, Post, Put, Query, UseGuards,
} from "@nestjs/common";
import { Database } from "../../db/connection";
import { AuthGuard } from "../auth/auth.guard";
import { CurrentUser } from "../auth/current-user.decorator";
import type { AuthUser } from "../auth/auth.types";
import { CANON, neighbours, parseReference } from "./canon";
import { findPlan, PLANS } from "./plans";

const verseColumns = `v.id as "verseId", b.name as book, b.book_order as "bookOrder", v.chapter, v.verse, v.text,
  concat(b.name, ' ', v.chapter, ':', v.verse) as reference,
  json_build_object('code', t.code, 'name', t.name) as translation`;
const verseTables = `bible_verses v join bible_books b on v.book_id=b.id
  join bible_translations t on t.id=v.translation_id`;

export const HIGHLIGHT_COLORS = ["yellow", "green", "blue", "pink", "purple"] as const;
const NOTE_LIMIT = 5000;

// Hand-picked so every day of a two-month cycle opens on a self-contained, encouraging verse.
const DAILY_VERSES: [number, number, number][] = [
  [43, 3, 16], [19, 23, 1], [20, 3, 5], [23, 40, 31], [45, 8, 28], [50, 4, 13], [24, 29, 11], [19, 46, 1],
  [40, 11, 28], [6, 1, 9], [45, 12, 2], [48, 5, 22], [49, 2, 8], [58, 11, 1], [59, 1, 5], [60, 5, 7],
  [62, 4, 19], [19, 119, 105], [20, 16, 3], [23, 41, 10], [25, 3, 22], [33, 6, 8], [40, 5, 14], [40, 6, 33],
  [41, 10, 27], [42, 6, 31], [43, 14, 27], [43, 15, 5], [44, 1, 8], [45, 5, 8], [45, 15, 13], [46, 10, 13],
  [46, 13, 4], [47, 5, 17], [47, 12, 9], [48, 2, 20], [49, 4, 32], [50, 4, 6], [51, 3, 23], [52, 5, 16],
  [55, 1, 7], [58, 4, 16], [58, 12, 1], [59, 4, 8], [60, 3, 15], [62, 1, 9], [66, 21, 4], [19, 27, 1],
  [19, 34, 18], [19, 37, 4], [19, 91, 1], [19, 139, 14], [21, 3, 1], [5, 31, 6], [2, 14, 14], [27, 2, 22],
  [36, 3, 17], [4, 6, 24], [14, 7, 14], [18, 19, 25], [43, 8, 32], [43, 11, 25],
];

function parseTranslation(code: unknown) {
  if (code === undefined || code === "") return "KJV";
  if (typeof code !== "string" || !/^[A-Za-z0-9-]{1,32}$/.test(code)) throw new BadRequestException("Unknown translation");
  return code.toUpperCase();
}

function parseBook(order: number) {
  const book = CANON[order - 1];
  if (!book) throw new NotFoundException("Book unavailable");
  return book;
}

@Controller("api/reading")
export class StudyController {
  constructor(private readonly database: Database) {}

  @Get("translations")
  async translations() {
    const result = await this.database.pool.query(`select code, name, language, license from bible_translations
      where is_active and exists (select 1 from bible_verses where translation_id=bible_translations.id)
      order by code='KJV' desc, name`);
    return { translations: result.rows };
  }

  @Get("books")
  books() {
    return { books: CANON };
  }

  @Get("books/:order/chapters/:chapter")
  async chapter(@Param("order", ParseIntPipe) order: number, @Param("chapter", ParseIntPipe) chapter: number,
    @Query("translation") translation?: string) {
    const book = parseBook(order);
    if (chapter < 1 || chapter > book.chapters) throw new NotFoundException("Chapter unavailable");
    const result = await this.database.pool.query(`select ${verseColumns} from ${verseTables}
      where t.code=$1 and b.book_order=$2 and v.chapter=$3 order by v.verse`, [parseTranslation(translation), order, chapter]);
    if (!result.rowCount) throw new NotFoundException("Chapter unavailable in this translation");
    return { book, chapter, verses: result.rows, ...neighbours(order, chapter) };
  }

  @Get("search")
  async search(@Query("q") query?: string, @Query("translation") translation?: string) {
    const text = typeof query === "string" ? query.trim() : "";
    if (text.length < 2 || text.length > 200) throw new BadRequestException("Search for 2 to 200 characters");
    const code = parseTranslation(translation);
    const reference = parseReference(text);
    if (reference) {
      const { book, chapter, verseStart, verseEnd } = reference;
      const result = await this.database.pool.query(`select ${verseColumns} from ${verseTables}
        where t.code=$1 and b.book_order=$2 and v.chapter=$3 and ($4::int is null or v.verse between $4 and $5)
        order by v.verse`, [code, book.order, chapter, verseStart ?? null, verseEnd ?? null]);
      return { kind: "reference", reference: { order: book.order, book: book.name, chapter, verse: verseStart ?? null }, verses: result.rows };
    }
    const result = await this.database.pool.query(`select ${verseColumns} from ${verseTables}
      where t.code=$1 and to_tsvector('english', v.text) @@ websearch_to_tsquery('english', $2)
      order by ts_rank(to_tsvector('english', v.text), websearch_to_tsquery('english', $2)) desc, b.book_order, v.chapter, v.verse
      limit 50`, [code, text]);
    return { kind: "text", reference: null, verses: result.rows };
  }

  @Get("verse-of-the-day")
  async verseOfTheDay(@Query("date") date?: string, @Query("translation") translation?: string) {
    const day = date ?? new Date().toISOString().slice(0, 10);
    const time = /^\d{4}-\d{2}-\d{2}$/.test(day) ? Date.parse(day + "T00:00:00Z") : NaN;
    if (Number.isNaN(time)) throw new BadRequestException("Use a YYYY-MM-DD date");
    const [order, chapter, verse] = DAILY_VERSES[Math.floor(time / 86_400_000) % DAILY_VERSES.length];
    const result = await this.database.pool.query(`select ${verseColumns} from ${verseTables}
      where t.code=$1 and b.book_order=$2 and v.chapter=$3 and v.verse=$4`, [parseTranslation(translation), order, chapter, verse]);
    if (!result.rowCount) throw new NotFoundException("Verse unavailable");
    return { date: day, verse: result.rows[0] };
  }

  @Get("annotations")
  @UseGuards(AuthGuard)
  async annotations(@CurrentUser() user: AuthUser, @Query("book") book?: string, @Query("chapter") chapter?: string) {
    const order = book === undefined ? null : Number(book);
    const number = chapter === undefined ? null : Number(chapter);
    if ((order !== null && !Number.isInteger(order)) || (number !== null && !Number.isInteger(number))) {
      throw new BadRequestException("Book and chapter must be numbers");
    }
    const result = await this.database.pool.query(`select a.color, a.note, a.updated_at as "updatedAt",
      json_build_object('verseId', v.id, 'book', b.name, 'bookOrder', b.book_order, 'chapter', v.chapter, 'verse', v.verse,
        'text', v.text, 'reference', concat(b.name, ' ', v.chapter, ':', v.verse),
        'translation', json_build_object('code', t.code, 'name', t.name)) as verse, v.id as "verseId"
      from verse_annotations a join ${verseTables} on v.id=a.verse_id
      where a.user_id=$1 and ($2::int is null or b.book_order=$2) and ($3::int is null or v.chapter=$3)
      order by ${order === null ? "a.updated_at desc" : "v.chapter, v.verse"}`, [user.id, order, number]);
    return { annotations: result.rows };
  }

  @Put("annotations/:verseId")
  @UseGuards(AuthGuard)
  async annotate(@CurrentUser() user: AuthUser, @Param("verseId", ParseUUIDPipe) verseId: string,
    @Body() body: { color?: unknown; note?: unknown }) {
    const color = body?.color ?? null, rawNote = body?.note ?? null;
    if (color !== null && !HIGHLIGHT_COLORS.includes(color as never)) throw new BadRequestException("Unknown highlight color");
    if (rawNote !== null && typeof rawNote !== "string") throw new BadRequestException("Notes must be text");
    const note = typeof rawNote === "string" && rawNote.trim() ? rawNote.trim() : null;
    if (note && note.length > NOTE_LIMIT) throw new BadRequestException(`Notes can be up to ${NOTE_LIMIT} characters`);
    if (color === null && note === null) {
      await this.database.pool.query("delete from verse_annotations where user_id=$1 and verse_id=$2", [user.id, verseId]);
      return { verseId, color: null, note: null, updatedAt: null };
    }
    const verse = await this.database.pool.query("select 1 from bible_verses where id=$1", [verseId]);
    if (!verse.rowCount) throw new NotFoundException("Verse unavailable");
    const result = await this.database.pool.query(`insert into verse_annotations(user_id, verse_id, color, note)
      values($1,$2,$3,$4) on conflict (user_id, verse_id) do update set color=excluded.color, note=excluded.note, updated_at=now()
      returning verse_id as "verseId", color, note, updated_at as "updatedAt"`, [user.id, verseId, color, note]);
    return result.rows[0];
  }

  @Delete("annotations/:verseId")
  @UseGuards(AuthGuard)
  @HttpCode(204)
  async removeAnnotation(@CurrentUser() user: AuthUser, @Param("verseId", ParseUUIDPipe) verseId: string) {
    await this.database.pool.query("delete from verse_annotations where user_id=$1 and verse_id=$2", [user.id, verseId]);
  }

  @Get("plans")
  plans() {
    return { plans: PLANS.map(({ id, title, description, days }) => ({ id, title, description, length: days.length })) };
  }

  @Get("plans/progress")
  @UseGuards(AuthGuard)
  async progress(@CurrentUser() user: AuthUser) {
    const result = await this.database.pool.query(`select e.plan_id as "planId", e.started_at as "startedAt",
      coalesce(array_agg(d.day order by d.day) filter (where d.day is not null), '{}') as "completedDays"
      from reading_plan_enrollments e left join reading_plan_days d on (d.user_id, d.plan_id)=(e.user_id, e.plan_id)
      where e.user_id=$1 group by e.plan_id, e.started_at order by e.started_at desc`, [user.id]);
    return { progress: result.rows.filter(row => findPlan(row.planId)) };
  }

  @Get("plans/:id")
  plan(@Param("id") id: string) {
    const plan = findPlan(id);
    if (!plan) throw new NotFoundException("Plan unavailable");
    return plan;
  }

  @Post("plans/:id/start")
  @UseGuards(AuthGuard)
  async start(@CurrentUser() user: AuthUser, @Param("id") id: string) {
    if (!findPlan(id)) throw new NotFoundException("Plan unavailable");
    await this.database.pool.query(`insert into reading_plan_enrollments(user_id, plan_id) values($1,$2)
      on conflict do nothing`, [user.id, id]);
    return this.enrollment(user.id, id);
  }

  @Put("plans/:id/days/:day")
  @UseGuards(AuthGuard)
  async markDay(@CurrentUser() user: AuthUser, @Param("id") id: string, @Param("day", ParseIntPipe) day: number,
    @Body() body: { completed?: unknown }) {
    const plan = findPlan(id);
    if (!plan) throw new NotFoundException("Plan unavailable");
    if (day < 1 || day > plan.days.length) throw new NotFoundException("Day unavailable");
    if (typeof body?.completed !== "boolean") throw new BadRequestException("Send completed as true or false");
    const enrolled = await this.database.pool.query("select 1 from reading_plan_enrollments where user_id=$1 and plan_id=$2", [user.id, id]);
    if (!enrolled.rowCount) throw new NotFoundException("Start this plan first");
    if (body.completed) {
      await this.database.pool.query(`insert into reading_plan_days(user_id, plan_id, day) values($1,$2,$3)
        on conflict do nothing`, [user.id, id, day]);
    } else {
      await this.database.pool.query("delete from reading_plan_days where user_id=$1 and plan_id=$2 and day=$3", [user.id, id, day]);
    }
    return this.enrollment(user.id, id);
  }

  @Delete("plans/:id")
  @UseGuards(AuthGuard)
  @HttpCode(204)
  async leave(@CurrentUser() user: AuthUser, @Param("id") id: string) {
    await this.database.pool.query("delete from reading_plan_enrollments where user_id=$1 and plan_id=$2", [user.id, id]);
  }

  private async enrollment(userId: string, planId: string) {
    const result = await this.database.pool.query(`select e.plan_id as "planId", e.started_at as "startedAt",
      coalesce(array_agg(d.day order by d.day) filter (where d.day is not null), '{}') as "completedDays"
      from reading_plan_enrollments e left join reading_plan_days d on (d.user_id, d.plan_id)=(e.user_id, e.plan_id)
      where e.user_id=$1 and e.plan_id=$2 group by e.plan_id, e.started_at`, [userId, planId]);
    return result.rows[0];
  }
}
