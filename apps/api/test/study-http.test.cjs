const { test } = require("node:test");
const assert = require("node:assert/strict");
const { randomUUID, randomBytes } = require("node:crypto");
const { createApp } = require("../dist/main");
const { Database } = require("../dist/db/connection");
const { digest } = require("../dist/session");
const { parseReference } = require("../dist/reading/study/canon");
const { PLANS } = require("../dist/reading/study/plans");

test("references parse common spellings and reject impossible chapters", () => {
  const cases = { "John 3:16": [43, 3, 16, 16], "1 Cor 13:4-7": [46, 13, 4, 7], "ps 23": [19, 23, undefined, undefined],
    "II Kings 2:11": [12, 2, 11, 11], "Song of Songs 2": [22, 2, undefined, undefined], "jn 1.1": [43, 1, 1, 1] };
  for (const [input, [order, chapter, start, end]] of Object.entries(cases)) {
    const parsed = parseReference(input);
    assert.deepEqual([parsed?.book.order, parsed?.chapter, parsed?.verseStart, parsed?.verseEnd], [order, chapter, start, end], input);
  }
  assert.equal(parseReference("Jude 2"), undefined);
  assert.equal(parseReference("love one another"), undefined);
});

test("every reading plan covers each chapter of its books exactly once", () => {
  for (const plan of PLANS) {
    const chapters = plan.days.flatMap(day => day.readings.map(r => r.order + ":" + r.chapter));
    assert.equal(new Set(chapters).size, chapters.length, plan.id);
    assert.ok(plan.days.every(day => day.readings.length > 0), plan.id);
  }
  assert.equal(PLANS.find(plan => plan.id === "bible-365").days.flatMap(day => day.readings).length, 1189);
});

test("readers browse, search, annotate and follow plans privately", async (t) => {
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const base = await app.getUrl();
  const db = app.get(Database).pool;
  const code = "T" + randomBytes(4).toString("hex").toUpperCase();
  const [translation, book] = [randomUUID(), randomUUID()];
  const people = [randomUUID(), randomUUID()];
  const tokens = people.map(() => "logos_" + randomBytes(24).toString("hex"));
  t.after(async () => {
    try {
      await db.query("delete from users where id=any($1::uuid[])", [people]);
      await db.query("delete from accounts where id=any($1::text[])", [people.map(id => "supabase:" + id)]);
      await db.query("delete from bible_translations where id=$1", [translation]);
      await db.query("delete from bible_books where id=$1", [book]);
    } finally { await app.close(); }
  });
  for (const [index, id] of people.entries()) {
    await db.query("insert into users(id,email) values($1,$2)", [id, id + "@example.invalid"]);
    await db.query("insert into accounts(id,username,password_hash) values($1,$2,'hosted')", ["supabase:" + id, id + "@example.invalid"]);
    await db.query("insert into account_sessions(digest,owner,expires_at) values($1,$2,$3)", [digest(tokens[index]), "supabase:" + id, Date.now() + 60_000]);
  }
  // A fixture translation placed at book 64 (3 John) keeps the real canon untouched.
  await db.query("insert into bible_translations(id,code,name,language,license) values($1,$2,'Fixture','en','Fixture')", [translation, code]);
  const existing = await db.query("select id from bible_books where book_order=64");
  const bookId = existing.rows[0]?.id ?? book;
  if (!existing.rowCount) await db.query("insert into bible_books(id,name,abbreviation,testament,book_order) values($1,'3 John','3 John','NEW',64)", [book]);
  const texts = ["Beloved, I wish above all things that thou mayest prosper", "Fixture shepherd verse", "Fixture lamp verse"];
  const verses = (await db.query(`insert into bible_verses(translation_id,book_id,chapter,verse,text,word_count)
    select $1,$2,1,i,($3::text[])[i],5 from generate_series(1,3) i returning id`, [translation, bookId, texts])).rows.map(row => row.id);

  const call = (method, path, token, body) => fetch(base + "/api/reading/" + path, { method,
    headers: { "content-type": "application/json", ...(token ? { authorization: "Bearer " + token } : {}) },
    body: body && JSON.stringify(body) });

  const chapter = await (await call("GET", `books/64/chapters/1?translation=${code}`)).json();
  assert.deepEqual(chapter.verses.map(v => v.verse), [1, 2, 3]);
  assert.deepEqual([chapter.previous, chapter.next], [{ order: 63, chapter: 1 }, { order: 65, chapter: 1 }]);
  assert.equal((await call("GET", `books/64/chapters/2?translation=${code}`)).status, 404);
  assert.equal((await call("GET", "books/67/chapters/1")).status, 404);
  assert.equal((await (await call("GET", "books")).json()).books.length, 66);

  const byReference = await (await call("GET", `search?translation=${code}&q=${encodeURIComponent("3 Jn 1:2-3")}`)).json();
  assert.equal(byReference.kind, "reference");
  assert.deepEqual(byReference.verses.map(v => v.verse), [2, 3]);
  const byWords = await (await call("GET", `search?translation=${code}&q=prospering`)).json();
  assert.equal(byWords.kind, "text");
  assert.deepEqual(byWords.verses.map(v => v.verseId), [verses[0]]);
  assert.equal((await call("GET", "search?q=a")).status, 400);

  assert.equal((await call("PUT", "annotations/" + verses[1], undefined, { color: "yellow" })).status, 401);
  assert.equal((await call("PUT", "annotations/" + verses[1], tokens[0], { color: "orange" })).status, 400);
  assert.equal((await call("PUT", "annotations/" + randomUUID(), tokens[0], { color: "blue" })).status, 404);
  const saved = await (await call("PUT", "annotations/" + verses[1], tokens[0], { color: "yellow", note: "  The Lord leads  " })).json();
  assert.deepEqual([saved.color, saved.note], ["yellow", "The Lord leads"]);
  await call("PUT", "annotations/" + verses[2], tokens[0], { color: "green" });
  const chapterNotes = await (await call("GET", "annotations?book=64&chapter=1", tokens[0])).json();
  assert.deepEqual(chapterNotes.annotations.map(a => a.verse.verse), [2, 3]);
  assert.deepEqual((await (await call("GET", "annotations", tokens[1])).json()).annotations, []);
  // Clearing both fields removes the annotation.
  await call("PUT", "annotations/" + verses[2], tokens[0], { color: null, note: "" });
  assert.equal((await call("DELETE", "annotations/" + verses[1], tokens[1])).status, 204);
  assert.deepEqual((await (await call("GET", "annotations", tokens[0])).json()).annotations.map(a => a.verseId), [verses[1]]);

  const catalogue = await (await call("GET", "plans")).json();
  assert.ok(catalogue.plans.some(plan => plan.id === "john-21" && plan.length === 21));
  assert.equal((await call("PUT", "plans/john-21/days/1", tokens[0], { completed: true })).status, 404);
  assert.equal((await call("POST", "plans/nope/start", tokens[0], {})).status, 404);
  assert.deepEqual((await (await call("POST", "plans/john-21/start", tokens[0], {})).json()).completedDays, []);
  await call("PUT", "plans/john-21/days/2", tokens[0], { completed: true });
  const progress = await (await call("PUT", "plans/john-21/days/1", tokens[0], { completed: true })).json();
  assert.deepEqual(progress.completedDays, [1, 2]);
  assert.equal((await call("PUT", "plans/john-21/days/22", tokens[0], { completed: true })).status, 404);
  assert.deepEqual((await (await call("PUT", "plans/john-21/days/2", tokens[0], { completed: false })).json()).completedDays, [1]);
  assert.deepEqual((await (await call("GET", "plans/progress", tokens[1])).json()).progress, []);
  assert.equal((await call("DELETE", "plans/john-21", tokens[0])).status, 204);
  assert.deepEqual((await (await call("GET", "plans/progress", tokens[0])).json()).progress, []);
});
