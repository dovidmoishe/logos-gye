const assert = require("node:assert/strict");
const { randomBytes, randomUUID } = require("node:crypto");
const { createServer } = require("node:http");
const { test } = require("node:test");
const { setTimeout: delay } = require("node:timers/promises");
const { exportJWK, generateKeyPair, SignJWT } = require("jose");
const { createApp } = require("../dist/main");
const { Database } = require("../dist/db/connection");
const { digest, readingIdentityDigest } = require("../dist/session");

async function start() {
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const db = app.get(Database).pool;
  const origin = await app.getUrl();
  return {
    db,
    close: () => app.close(),
    post: (path, body, headers = {}) => fetch(origin + "/api/" + path, {
      method: "POST",
      headers: { "content-type": "application/json", ...headers },
      body: JSON.stringify(body),
    }),
    get: (path, headers) => fetch(origin + "/api/" + path, { headers }),
  };
}

test("deletion-only email verification cannot open a new account and deleting revokes sessions and data", async (t) => {
  const { db, close, post, get } = await start();
  const email = randomUUID() + "@example.test";
  const other = randomUUID();
  const code = "123456";
  let subject;
  await db.query("insert into accounts values ($1,$2,'fixture')", [other, other]);
  t.after(async () => {
    try {
      await db.query("delete from login_challenges where email=$1", [email]);
      await db.query("delete from waitlist where email=$1", [email]);
      await db.query("delete from accounts where id=$1 or username=$2", [other, email]);
      await db.query("delete from users where email=$1", [email]);
      if (subject) await db.query("delete from deleted_reading_identities where digest=$1", [readingIdentityDigest(subject)]);
    } finally {
      await close();
    }
  });
  async function issue() {
    const challenge = randomBytes(32).toString("base64url");
    await db.query(`insert into login_challenges values ($1,$2,$3,$4,$4,1,0)
      on conflict (email) do update set challenge_hash=excluded.challenge_hash,code_hash=excluded.code_hash,sent_at=excluded.sent_at, attempts=0`,
      [email, digest(challenge), digest(challenge + code), Date.now()]);
    return challenge;
  }
  const verify = (challenge, fields) => post("auth/verify", { email, challenge, token: code, ...fields });

  assert.equal((await verify(await issue(), { client: "web", existingOnly: true })).status, 404);
  assert.equal((await db.query("select 1 from users where email=$1", [email])).rowCount, 0);
  const native = await (await verify(await issue(), {})).json();
  subject = native.user.id;
  const account = "supabase:" + subject;
  const nativeHeaders = { authorization: "Bearer " + native.access_token };
  const browser = await verify(await issue(), { client: "web", existingOnly: true });
  assert.equal(browser.status, 200);
  const browserHeaders = { cookie: browser.headers.get("set-cookie").split(";")[0] };
  const pending = await issue();

  const device = randomUUID();
  const incoming = randomUUID();
  const outgoing = randomUUID();
  await db.query("insert into waitlist (email) values ($1)", [email]);
  await db.query("insert into user_events(user_id,event_type) values ($1,'VERSE_SAVE')", [subject]);
  await db.query("insert into devices(id,owner,name,pairing_expires_at) values($1,$2,'Fixture',0)", [device, account]);
  await db.query(`insert into account_agreements(id,owner,recipient,invite_address,status,scope,created_at,expires_at)
    values($1,$2,null,$3,'Pending','weekly-blocked-counts-v1',0,1),
          ($4,$5,$2,$2,'Connected','weekly-blocked-counts-v1',0,1)`, [incoming, other, email, outgoing, account]);
  await db.query("insert into agreement_weekly_reports(agreement_id,week_start,observed_hours,grouped_requests) values($1,0,null,0)", [outgoing]);
  await db.query("insert into partner_mail(agreement_id,kind,period,next_attempt) values($1,'weekly',0,0)", [outgoing]);

  assert.equal((await post("account/delete", { confirmation: "DELETE" })).status, 401);
  assert.equal((await post("account/delete", {}, browserHeaders)).status, 400);
  assert.equal((await post("account/delete", { confirmation: "DELETE" }, { ...browserHeaders, "sec-fetch-site": "cross-site" })).status, 403);
  const deleted = await post("account/delete", { confirmation: "DELETE" }, browserHeaders);
  assert.equal(deleted.status, 204);
  assert.match(deleted.headers.get("set-cookie"), /logos_session=;/);
  assert.equal((await get("account", browserHeaders)).status, 401);
  assert.equal((await get("account", nativeHeaders)).status, 401);
  assert.equal((await verify(pending, {})).status, 401);
  const checks = await Promise.all([
    db.query("select 1 from accounts where id=$1", [account]),
    db.query("select 1 from users where id=$1", [subject]),
    db.query("select 1 from user_events where user_id=$1", [subject]),
    db.query("select 1 from devices where id=$1", [device]),
    db.query("select 1 from account_agreements where id=any($1)", [[incoming, outgoing]]),
    db.query("select 1 from agreement_weekly_reports where agreement_id=$1", [outgoing]),
    db.query("select 1 from partner_mail where agreement_id=$1", [outgoing]),
    db.query("select 1 from waitlist where email=$1", [email]),
  ]);
  assert.deepEqual(checks.map((result) => result.rowCount), Array(checks.length).fill(0));
  assert.equal((await db.query("select 1 from accounts where id=$1", [other])).rowCount, 1);
});

test("legacy removal is retryable and an old provider token cannot recreate a deleted identity", async (t) => {
  const subject = randomUUID();
  const email = subject + "@example.test";
  const { publicKey, privateKey } = await generateKeyPair("ES256");
  const jwk = { ...await exportJWK(publicKey), kid: "deletion-test", alg: "ES256" };
  const adminRequests = [];
  let responseStatus = 503;
  const remoteDeletionStarted = Promise.withResolvers();
  const finishRemoteDeletion = Promise.withResolvers();
  const issuer = createServer(async (req, res) => {
    res.setHeader("content-type", "application/json");
    if (req.url === "/auth/v1/.well-known/jwks.json") return res.end(JSON.stringify({ keys: [jwk] }));
    adminRequests.push([req.method, req.url, req.headers.apikey, req.headers.authorization]);
    res.statusCode = responseStatus;
    if (responseStatus === 404) {
      remoteDeletionStarted.resolve();
      await finishRemoteDeletion.promise;
    }
    res.end(JSON.stringify(responseStatus === 404 ? { error_code: "user_not_found" } : {}));
  });
  await new Promise((resolve) => issuer.listen(0, "127.0.0.1", resolve));
  const provider = "http://127.0.0.1:" + issuer.address().port;
  const { SUPABASE_URL: previousUrl, SUPABASE_SERVICE_ROLE_KEY: previousKey } = process.env;
  process.env.SUPABASE_URL = provider;
  process.env.SUPABASE_SERVICE_ROLE_KEY = "fixture-key";
  t.after(() => {
    issuer.close();
    if (previousUrl === undefined) delete process.env.SUPABASE_URL;
    else process.env.SUPABASE_URL = previousUrl;
    if (previousKey === undefined) delete process.env.SUPABASE_SERVICE_ROLE_KEY;
    else process.env.SUPABASE_SERVICE_ROLE_KEY = previousKey;
  });

  const { db, close, post, get } = await start();
  t.after(async () => {
    try {
      await db.query("delete from accounts where id=$1", ["supabase:" + subject]);
      await db.query("delete from users where id=$1", [subject]);
      await db.query("delete from deleted_reading_identities where digest=$1", [readingIdentityDigest(subject)]);
    } finally {
      await close();
    }
  });
  const token = await new SignJWT({ email }).setSubject(subject).setAudience("authenticated")
    .setIssuer(provider + "/auth/v1").setExpirationTime("5m")
    .setProtectedHeader({ kid: jwk.kid, alg: jwk.alg }).sign(privateKey);
  const headers = { authorization: "Bearer " + token };
  assert.equal((await get("account", headers)).status, 200);
  const remove = () => post("account/delete", { confirmation: "DELETE" }, headers);
  assert.equal((await remove()).status, 503);
  assert.equal((await get("account", headers)).status, 200);
  responseStatus = 404;
  const deleting = remove();
  await Promise.race([
    remoteDeletionStarted.promise,
    deleting.then(() => { throw new Error("Deletion never reached the legacy provider."); }),
  ]);
  const concurrentLogin = get("account", headers);
  let waiting = false;
  try {
    // The concurrent JWT request reaches the identity lock while legacy deletion is in flight.
    for (let attempt = 0; attempt < 100 && !waiting; attempt++) {
      const result = await db.query(`select 1 from pg_locks where locktype = 'advisory' and not granted
        and database = (select oid from pg_database where datname = current_database())`);
      waiting = result.rowCount > 0;
      if (!waiting) await delay(10);
    }
  } finally {
    finishRemoteDeletion.resolve();
  }
  assert.equal((await deleting).status, 204);
  assert.equal((await concurrentLogin).status, 401);
  assert.equal(waiting, true);
  assert.equal((await get("account", headers)).status, 401);
  assert.equal((await get("reading/users/me", headers)).status, 401);
  assert.equal((await db.query("select 1 from users where id=$1", [subject])).rowCount, 0);
  assert.deepEqual(adminRequests, Array(2).fill(["DELETE", "/auth/v1/admin/users/" + subject, "fixture-key", "Bearer fixture-key"]));
});
