const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const net = require("node:net");
const { test } = require("node:test");
const { createApp } = require("../dist/main");
const { Database } = require("../dist/db/connection");

test("readiness degrades after transport failures and recovers after acceptance", async (t) => {
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const base = await app.getUrl();
  const originalEnv = { ...process.env };
  const emails = [];
  t.after(async () => {
    for (const key of ["LOGOS_REQUIRE_MAIL", "SENVIOK_API_KEY", "PARTNER_SMTP_URL", "PARTNER_MAIL_FROM"]) {
      if (originalEnv[key] === undefined) delete process.env[key];
      else process.env[key] = originalEnv[key];
    }
    try {
      await app.get(Database).pool.query("delete from login_challenges where email=any($1::text[])", [emails]);
    } finally {
      await app.close();
    }
  });
  // Enable the production check after startup so the test never drains the shared outbox.
  process.env.LOGOS_REQUIRE_MAIL = "true";
  process.env.PARTNER_MAIL_FROM = "sender@example.test";
  delete process.env.PARTNER_SMTP_URL;
  process.env.SENVIOK_API_KEY = "synthetic";
  const realFetch = global.fetch;
  let rejection = 422;
  let providerRequests = 0;
  t.mock.method(global, "fetch", (url, options) => {
    if (String(url) !== "https://api.senviok.live/v1/emails") return realFetch(url, options);
    providerRequests++;
    return Promise.resolve(new Response(null, { status: rejection }));
  });
  const readiness = async () => (await realFetch(base + "/ready")).status;
  const requestCode = async () => {
    const email = randomUUID() + "@example.test";
    emails.push(email);
    const r = await realFetch(base + "/api/auth/otp", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ email }),
    });
    return r.status;
  };
  assert.equal(await readiness(), 200);
  assert.equal(providerRequests, 0);
  assert.equal(await requestCode(), 503);
  assert.equal(await requestCode(), 503);
  assert.equal(await readiness(), 200);
  rejection = 401;
  assert.equal(await requestCode(), 503);
  assert.equal(await readiness(), 200);
  assert.equal(await requestCode(), 503);
  assert.equal(await readiness(), 503);
  rejection = 202;
  assert.equal(await requestCode(), 200);
  assert.equal(await readiness(), 200);
});

test("SMTP readiness verifies without submitting any email", async (t) => {
  const server = net.createServer();
  const commands = [];
  let connections = 0;
  let refuse = false;
  server.on("connection", (socket) => {
    connections++;
    socket.setEncoding("utf8");
    if (refuse) {
      socket.end("421 unavailable\r\n");
      return;
    }
    socket.write("220 mail.example.test ready\r\n");
    socket.on("data", (chunk) => {
      for (const command of chunk.trim().split("\r\n")) {
        commands.push(command.split(" ")[0]);
        if (command.startsWith("EHLO ")) socket.write("250 mail.example.test\r\n");
        else if (command === "QUIT") socket.end("221 goodbye\r\n");
        else socket.write("500 unexpected command\r\n");
      }
    });
  });
  await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const app = await createApp({ logger: false });
  await app.listen(0, "127.0.0.1");
  const originalEnv = { ...process.env };
  t.after(async () => {
    for (const key of ["LOGOS_REQUIRE_MAIL", "SENVIOK_API_KEY", "PARTNER_SMTP_URL", "PARTNER_MAIL_FROM"]) {
      if (originalEnv[key] === undefined) delete process.env[key];
      else process.env[key] = originalEnv[key];
    }
    await app.close();
  });
  process.env.LOGOS_REQUIRE_MAIL = "true";
  process.env.PARTNER_SMTP_URL = "smtp://127.0.0.1:" + server.address().port;
  delete process.env.SENVIOK_API_KEY;
  process.env.PARTNER_MAIL_FROM = "sender@example.test";
  const start = Date.now();
  const clock = t.mock.method(Date, "now", () => start);
  const readiness = async () => (await fetch((await app.getUrl()) + "/ready")).status;
  assert.deepEqual(await Promise.all([readiness(), readiness()]), [200, 200]);
  assert.equal(connections, 1);
  assert.deepEqual(commands, ["EHLO", "QUIT"]);
  refuse = true;
  clock.mock.mockImplementation(() => start + 16_000);
  assert.equal(await readiness(), 503);
  refuse = false;
  clock.mock.mockImplementation(() => start + 32_000);
  assert.equal(await readiness(), 200);
});
