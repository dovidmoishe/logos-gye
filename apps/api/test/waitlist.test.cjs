const { test } = require("node:test");
const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { eq } = require("drizzle-orm");
const { createApp } = require("../dist/main");
const { Database } = require("../dist/db/connection");
const { waitlist } = require("../dist/db/schema");

test("public waitlist rejects malformed email and handles concurrent duplicate signups", async (t) => {
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const db = app.get(Database).db;
  const email = randomUUID() + "@example.test";
  t.after(async () => {
    try {
      await db.delete(waitlist).where(eq(waitlist.email, email));
    } finally {
      await app.close();
    }
  });
  const url = (await app.getUrl()) + "/api/waitlist";
  const join = (email) =>
    fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email }),
    });
  assert.equal((await join("invalid")).status, 400);
  const responses = await Promise.all([
    join(email),
    join(" " + email.toUpperCase() + " "),
  ]);
  for (const response of responses) {
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { joined: true });
  }
  assert.equal(
    (await db.select().from(waitlist).where(eq(waitlist.email, email))).length,
    1,
  );
});
