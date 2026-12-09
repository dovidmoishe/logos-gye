const { test } = require("node:test");
const assert = require("node:assert/strict");
const { randomUUID, createHmac } = require("node:crypto");
const { createServer } = require("node:http");
const dns = require("dns-packet");
const { createApp } = require("../dist/main");
const { Database } = require("../dist/db/connection");
const { AccountService } = require("../dist/accounts");
const { digest } = require("../dist/session");
const { Agreements } = require("../dist/agreements");
const { deviceResolver } = require("../dist/reporting/adguard");
const { publishHostedWeek } = require("../dist/reporting/hosted-week");
const { monday, week, reportScope } = require("../dist/reporting/week");

test("device DNS returns real wire answers and only adult-list blocks enter the partner report", async (t) => {
  const fixture = "nudity.testcategory.com";
  const adult = process.env.ADGUARD_TEST_BLOCKED_HOST || "blocked.example.test";
  const upstream = createServer(async (req, res) => {
    if (req.url === "/control/filtering/status") {
      return res.end(
        JSON.stringify({
          enabled: true,
          filters: [{ id: 1001, enabled: true, rules_count: 1 }],
        }),
      );
    }
    if (req.url.startsWith("/control/filtering/check_host?")) {
      const host = new URL(req.url, "http://local").searchParams.get("name");
      return res.end(
        JSON.stringify({
          reason: "FilteredBlackList",
          rules: [{ filter_list_id: host === adult ? 1001 : 22 }],
        }),
      );
    }
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const query = dns.decode(Buffer.concat(chunks));
    const [q] = query.questions;
    res.setHeader("content-type", "application/dns-message");
    res.end(
      dns.encode({
        id: query.id,
        type: "response",
        questions: [q],
        answers: [
          {
            ...q,
            ttl: 10,
            data:
              q.name === "example.com"
                ? "93.184.216.34"
                : q.type === "AAAA"
                  ? "::"
                  : "0.0.0.0",
          },
        ],
      }),
    );
  });
  await new Promise((resolve) => upstream.listen(0, "127.0.0.1", resolve));
  t.after(() => upstream.close());
  process.env.ADGUARD_INTERNAL_ORIGIN =
    process.env.ADGUARD_TEST_ORIGIN ||
    "http://127.0.0.1:" + upstream.address().port;
  process.env.ADGUARD_PUBLIC_ORIGIN = "https://dns.example.test";
  process.env.ADGUARD_DEVICE_SECRET = randomUUID();
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const db = app.get(Database),
    service = app.get(AccountService),
    agreements = app.get(Agreements);
  const owner = { id: randomUUID(), username: randomUUID() + "@example.test" };
  const partner = {
    id: randomUUID(),
    username: randomUUID() + "@example.test",
  };
  t.after(async () => {
    await db.pool.query("delete from accounts where id=any($1)", [
      [owner.id, partner.id],
    ]);
    await app.close();
  });
  for (const u of [owner, partner])
    await db.pool.query(
      "insert into accounts(id,username,password_hash) values($1,$2,'fixture')",
      [u.id, u.username],
    );
  const device = await service.connectInstallation(
    owner.id,
    randomUUID(),
    true,
    null,
  );
  const secret = randomUUID();
  const sessionExpiry = Date.now() + 86400000;
  await db.pool.query("insert into account_sessions(digest,owner,expires_at) values($1,$2,$3)", [digest(secret), owner.id, sessionExpiry]);
  const origin = await app.getUrl();
  const url = origin + new URL(deviceResolver(device.id, digest(secret))).pathname;
  const send = (name, type = "A", method = "POST", endpoint = url) => {
    const wire = dns.encode({
      type: "query",
      flags: dns.RECURSION_DESIRED,
      questions: [{ name, type }],
    });
    return method === "GET"
      ? fetch(endpoint + "?dns=" + wire.toString("base64url"))
      : fetch(endpoint, {
          method,
          headers: { "content-type": "application/dns-message" },
          body: wire,
        });
  };
  const [agreement] = await agreements.invite(
    owner,
    partner.username,
    reportScope,
    device.id,
  );
  await agreements.respond(partner, agreement.id, "accept", reportScope, device.id);
  await agreements.setAlerts(owner, agreement.id, true);
  await agreements.setAlerts(partner, agreement.id, true);
  const answer = async (name, type, method) => {
    const r = await send(name, type, method);
    assert.equal(r.status, 200);
    return dns
      .decode(Buffer.from(await r.arrayBuffer()))
      .answers.map((a) => a.data);
  };
  const secondPhone = await service.connectInstallation(owner.id, randomUUID(), true, null, "android");
  const secondURL = (await app.getUrl()) + new URL(deviceResolver(secondPhone.id, digest(secret))).pathname;
  assert.equal((await send(adult, "A", "POST", secondURL)).status, 200);
  assert.equal((await db.pool.query(
    "select 1 from agreement_reporting_sources where agreement_id=$1", [agreement.id]
  )).rowCount, 0);
  assert.equal((await fetch(url + "bad")).status, 403);
  assert.deepEqual(await answer(fixture), ["0.0.0.0"]);
  const allowed = await answer("example.com", "A", "GET");
  assert.ok(allowed.length && !allowed.includes("0.0.0.0"));
  if (!process.env.ADGUARD_TEST_ORIGIN)
    await answer("malware-only.example.test");
  assert.deepEqual(await answer(adult), ["0.0.0.0"]);
  assert.deepEqual(await answer(adult, "AAAA", "GET"), ["::"]);
  const recorded = () =>
    db.pool.query(
      "select count(*)::int as n from agreement_live_blocks where agreement_id=$1",
      [agreement.id],
    );
  for (let i = 0; i < 80 && (await recorded()).rows[0].n < 2; i++)
    await new Promise((r) => setTimeout(r, 25));
  assert.equal((await recorded()).rows[0].n, 2);
  assert.deepEqual(await agreements.liveReport(partner, agreement.id), {
    status: "observed",
    groupedRequests: 1,
  });
  if (process.env.ADGUARD_TEST_MAILPIT) {
    const mail = new URL("/api/v1/search", process.env.ADGUARD_TEST_MAILPIT);
    mail.searchParams.set(
      "query",
      "to:" + partner.username + ' subject:"Could you check in?"',
    );
    let received = 0;
    for (let i = 0; i < 32 && !received; i++) {
      received = (await (await fetch(mail)).json()).messages.length;
      if (!received) await new Promise((r) => setTimeout(r, 250));
    }
    assert.equal(received, 1);
  } else {
    const jobs = await db.pool.query(
      "select count(*)::int as n from partner_mail where agreement_id=$1 and kind='check-in'",
      [agreement.id],
    );
    assert.equal(jobs.rows[0].n, 1);
  }
  const end = monday(Date.now()), start = end - week;
  const query = (sql, args = []) => db.pool.query(sql, [agreement.id, ...args]);
  assert.equal((await query("select count(*)::int n from agreement_resolver_hours where agreement_id=$1")).rows[0].n, 1);
  await query("update account_agreements set accepted_at=$2 where id=$1", [start]);
  await query("update agreement_reporting_sources set registered_at=$2 where agreement_id=$1", [start]);
  await query("insert into agreement_resolver_hours values ($1,$2)", [start]);
  await query(`insert into agreement_live_blocks values ($1,'domain',$2),($1,'domain',$3),($1,'domain',$4),($1,'domain',$5)`,
    [start, start + 1000, start + 600000, end]);
  await publishHostedWeek(db, end);
  const reports = () => query("select grouped_requests,observed_hours from agreement_weekly_reports where agreement_id=$1");
  assert.equal((await reports()).rowCount, 0);
  await Promise.all([publishHostedWeek(db, end + 60000), publishHostedWeek(db, end + 60000)]);
  assert.deepEqual((await reports()).rows, [{ grouped_requests: 2, observed_hours: 1 }]);
  const published = await agreements.weeklyReport(partner, agreement.id);
  assert.equal(published.groupedRequests, null);
  assert.deepEqual(published.observations, { groupedRequests: 2, coverage: "gaps" });
  assert.equal((await query("select 1 from partner_mail where agreement_id=$1 and kind='weekly'")).rowCount, 1);
  const client = await db.pool.connect();
  try {
    await client.query("begin");
    for (const table of ["agreement_weekly_reports", "partner_mail", "agreement_resolver_hours", "agreement_live_blocks"]) {
      await client.query(`delete from ${table} where agreement_id=$1`, [agreement.id]);
    }
    await publishHostedWeek({ pool: client }, end + 60000);
    const empty = await client.query("select grouped_requests,observed_hours from agreement_weekly_reports where agreement_id=$1", [agreement.id]);
    assert.deepEqual(empty.rows, [{ grouped_requests: 0, observed_hours: 0 }]);
  } finally {
    await client.query("rollback");
    client.release();
  }
  const legacySignature = createHmac("sha256", process.env.ADGUARD_DEVICE_SECRET).update("resolver:" + device.id).digest("base64url");
  const legacyURL = origin + "/dns-query/" + device.id + "." + legacySignature;
  async function privateFiltering(endpoint) {
    for (const [name, method] of [[adult, "POST"], ["example.com", "GET"]]) {
      const response = await send(name, "A", method, endpoint);
      assert.equal(response.status, 200);
      assert.equal(response.headers.get("X-Logos-Reporting"), "disconnected");
      const addresses = dns.decode(Buffer.from(await response.arrayBuffer())).answers.map(a => a.data);
      assert.ok(addresses.length);
      assert.equal(addresses.includes("0.0.0.0"), name === adult);
    }
  }
  const before = (await recorded()).rows[0].n;
  await privateFiltering(legacyURL);
  await db.pool.query("update account_sessions set expires_at=0 where digest=$1", [digest(secret)]);
  await privateFiltering(url);
  assert.equal((await recorded()).rows[0].n, before);
  await db.pool.query("update account_sessions set expires_at=$2 where digest=$1", [digest(secret), sessionExpiry]);
  await agreements.respond(owner, agreement.id, "revoke");
  assert.equal((await reports()).rowCount, 0);
  assert.equal((await query("select 1 from agreement_resolver_hours where agreement_id=$1")).rowCount, 0);
  await service.remove(owner.id, device.id);
  await privateFiltering(url);
  const replacement = await service.connectInstallation(owner.id, randomUUID(), true, null);
  const replacementURL = origin + new URL(deviceResolver(replacement.id, digest(secret))).pathname;
  const renewed = await send("example.com", "A", "POST", replacementURL);
  assert.equal(renewed.status, 200);
  assert.equal(renewed.headers.get("X-Logos-Reporting"), null);
  await service.logout(secret);
  await privateFiltering(replacementURL);
  const legacyBearer = randomUUID();
  const legacyRequest = { headers: { authorization: "Bearer " + legacyBearer } };
  const legacyResolver = await service.resolverForDevice(replacement.id, owner.id, legacyRequest, Math.floor(sessionExpiry / 1000));
  const migratedURL = origin + new URL(legacyResolver).pathname;
  assert.equal((await send("example.com", "A", "GET", migratedURL)).headers.get("X-Logos-Reporting"), null);
  const logout = await fetch(origin + "/api/auth/logout", { method: "POST", headers: { ...legacyRequest.headers, "content-type": "application/json" }, body: "{}" });
  assert.equal(logout.status, 204);
  await privateFiltering(migratedURL);

  // Hold the account lookup open. DNS must return while the lock is still held.
  const held = await db.pool.connect();
  let timeout;
  try {
    await held.query("begin");
    await held.query("lock table devices in access exclusive mode");
    const response = await Promise.race([
      send(adult),
      new Promise((_, reject) => { timeout = setTimeout(() => reject(Error("DNS waited for reporting")), 5000); }),
    ]);
    assert.equal(response.status, 200);
    assert.deepEqual(dns.decode(Buffer.from(await response.arrayBuffer())).answers.map(a => a.data), ["0.0.0.0"]);
  } finally {
    clearTimeout(timeout);
    await held.query("rollback");
    held.release();
  }
});
