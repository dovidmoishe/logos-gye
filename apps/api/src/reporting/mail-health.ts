import { Injectable } from "@nestjs/common";
import { MailServiceUnavailable, partnerEmailTransport } from "./partner-email";

const observationWindow = 5 * 60_000;
const probeInterval = 15_000;

@Injectable()
export class MailHealth {
  private outage?: { last: number; failedAgain: boolean };
  private probe?: { expires: number; result: Promise<boolean> };

  async send<T>(deliver: () => Promise<T>): Promise<T> {
    try {
      const result = await deliver();
      this.outage = undefined;
      return result;
    } catch (error) {
      if (error instanceof MailServiceUnavailable) {
        const now = Date.now();
        this.outage = {
          last: now,
          failedAgain: this.outage !== undefined && now - this.outage.last < observationWindow,
        };
      }
      throw error;
    }
  }

  async ready() {
    if (process.env.LOGOS_REQUIRE_MAIL !== "true") return true;
    if (process.env.PARTNER_SMTP_URL && !await this.verifySmtp()) return false;
    const outage = this.outage;
    return !outage?.failedAgain || Date.now() - outage.last >= observationWindow;
  }

  private verifySmtp() {
    const now = Date.now();
    if (this.probe && this.probe.expires > now) return this.probe.result;
    const smtp = partnerEmailTransport(
      process.env.PARTNER_MAIL_FROM ?? "",
      undefined,
      process.env.PARTNER_SMTP_URL,
    );
    const result = smtp?.verify
      ? smtp.verify().catch(() => false).finally(() => smtp.close())
      : Promise.resolve(false);
    this.probe = { expires: now + probeInterval, result };
    return result;
  }
}
