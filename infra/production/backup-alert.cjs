// The systemd unit runs this in the API container to use its configured sender.
const { partnerEmailTransport } = require("./apps/api/dist/reporting/partner-email.js");
const { randomUUID } = require("node:crypto");

async function notify() {
  const recipient = process.env.LOGOS_BACKUP_ALERT_TO;
  const kind = process.env.LOGOS_BACKUP_ALERT_KIND;
  if (!recipient || !["backup", "drill"].includes(kind)) {
    throw new Error("Configure the backup alert recipient and event.");
  }
  const transport = partnerEmailTransport(
    process.env.PARTNER_MAIL_FROM,
    process.env.SENVIOK_API_KEY,
    process.env.PARTNER_SMTP_URL,
  );
  if (!transport) throw new Error("Configure a backup alert mail transport.");
  const drill = kind === "drill";
  const subject = drill ? "[Test] Logos backup failure alert" : "Logos production backup failed";
  const text = drill
    ? "The backup alert drill failed as intended. Receiving this message confirms the failure notification reached the operator."
    : "The production backup job failed. Check the logos-backup.service journal and the latest verified archive in R2.";
  try {
    await transport.send({
      to: recipient, subject, text, html: `<p>${text}</p>`,
      messageId: `<backup-${randomUUID()}@logos.notifications>`,
    });
  } finally {
    transport.close();
  }
}

notify().catch(() => {
  console.error("Logos backup failure email could not be sent.");
  process.exitCode = 1;
});
