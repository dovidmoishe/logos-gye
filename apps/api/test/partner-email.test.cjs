const { test } = require("node:test");
const assert = require("node:assert/strict");
const { partnerMailContent, partnerEmailTransport } = require("../dist/reporting/partner-email");

test("Senviok receives visible HTML and plain text for every partner notification", async (t) => {
  const link = "https://app.example.test/partners";
  const transport = partnerEmailTransport("sender@example.test", "test-key");
  const sent = [];
  t.mock.method(global, "fetch", async (_url, options) => {
    sent.push(JSON.parse(options.body));
    return Response.json({ id: "receipt" });
  });
  for (const kind of ["invitation", "check-in", "weekly", "protection-off", "protection-unknown"]) {
    await transport.send({ ...partnerMailContent(kind, link), to: "partner@example.test", messageId: kind });
    const { text, html } = sent.at(-1);
    const [body, destination] = text.split("\n\n");
    assert.ok(body.length > 0);
    assert.equal(destination, link);
    assert.ok(html.includes(`<p>${body}</p>`));
    assert.ok(html.includes(`href="${link}"`));
  }
});
