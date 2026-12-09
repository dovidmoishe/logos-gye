import nodemailer from "nodemailer";

export class MailServiceUnavailable extends Error {}

type Message = { to: string; subject: string; text: string; html: string; messageId: string };

type Transport = {
  send(message: Message): Promise<unknown>;
  verify?(): Promise<boolean>;
  close(): void;
};

const notifications = {
  "protection-unknown": ["Your partner’s phone hasn’t checked in", "Logos has gone 48 hours without a protection update from the agreed phone. It may be offline or background refresh may be delayed. Its protection status is unknown."],
  "protection-off": ["A protection setting was off", "Your partner’s phone reported that a monitored protection setting was off during its last check. The setting may have changed since then."],
  invitation: ["You have a Logos invitation", "Sign in with this email address to review your invitation."],
  "check-in": ["Could you check in?", "You and your Logos partner asked for a heads-up after a filter block. A quick, kind message might help. Sign in to see your agreement."],
  weekly: ["Your Logos weekly report is ready", "Sign in to view your weekly report."],
} as const;

export function partnerMailContent(kind: keyof typeof notifications, link: string) {
  const [subject, body] = notifications[kind];
  const href = link.replaceAll("&", "&amp;").replaceAll('"', "&quot;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
  return {
    subject,
    text: body + "\n\n" + link,
    html: `<p>${body}</p><p><a href="${href}">Open Logos</a></p>`,
  };
}

export function partnerEmailTransport(from: string, apiKey?: string, smtpUrl?: string): Transport | undefined {
  if (apiKey && smtpUrl) throw new Error("Choose one partner email transport.");
  if (apiKey) {
    return {
      async send(message: Message) {
        let response: Response;
        try {
          response = await fetch("https://api.senviok.live/v1/emails", {
            method: "POST",
            redirect: "error",
            signal: AbortSignal.timeout(10000),
            headers: { authorization: "Bearer " + apiKey, "content-type": "application/json" },
            body: JSON.stringify({ from, to: message.to, subject: message.subject, text: message.text, html: message.html }),
          });
        } catch {
          throw new MailServiceUnavailable();
        }
        if (response.status === 401 || response.status === 429 || response.status >= 500)
          throw new MailServiceUnavailable();
        if (!response.ok) throw new Error("Senviok HTTP " + response.status);
        // A successful HTTP response means the provider accepted the message.
        // An unreadable receipt after acceptance should not cause a second send.
        await response.body?.cancel().catch(() => {});
      },
      close() {},
    };
  }
  if (!smtpUrl) return;
  const smtp = new URL(smtpUrl);
  if (!["smtp:", "smtps:"].includes(smtp.protocol)) throw new Error("Configure an SMTP transport");
  smtp.searchParams.set("connectionTimeout", "10000");
  smtp.searchParams.set("greetingTimeout", "10000");
  smtp.searchParams.set("socketTimeout", "15000");
  const transport = nodemailer.createTransport(smtp.href);
  return {
    async send(message: Message) {
      try {
        return (await transport.sendMail({ ...message, from, to: { name: "", address: message.to } })).messageId;
      } catch (error) {
        if (typeof error === "object" && error && "code" in error &&
            ["EAUTH", "EDNS", "ECONNECTION", "ESOCKET", "ETIMEDOUT", "ETLS"].some(code => code === error.code))
          throw new MailServiceUnavailable();
        throw error;
      }
    },
    async verify() {
      const probe = new URL(smtp);
      probe.searchParams.set("dnsTimeout", "3000");
      probe.searchParams.set("connectionTimeout", "3000");
      probe.searchParams.set("greetingTimeout", "3000");
      probe.searchParams.set("socketTimeout", "3000");
      const connection = nodemailer.createTransport(probe.href);
      try {
        return await connection.verify();
      } finally {
        connection.close();
      }
    },
    close() { transport.close(); },
  };
}
