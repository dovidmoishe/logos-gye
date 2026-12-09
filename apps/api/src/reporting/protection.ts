import { BadRequestException, Body, Controller, Get, Headers, Post, UnauthorizedException } from "@nestjs/common";
import { sql } from "drizzle-orm";
import { Database } from "../db/connection";
import { digest } from "../session";
import { day, reportScope } from "./week";

// Updating the agreement and inserting its outbox job in one statement lets workers race safely.
export function queueProtectionGaps(now: number, device?: string) {
  const stale = sql`coalesce(gap_seen_at, greatest(owner_gap_at, partner_gap_at)) <= ${now - 2 * day}`;
  const kind = sql`case when ${stale} then 'protection-unknown' else 'protection-off' end`;
  return sql`
    with pending as (
      update account_agreements set gap_notice=${kind}, gap_notice_at=${now}
      where status='Connected' and scope=${reportScope} and gap_device=reporting_device and owner_gap_at is not null and partner_gap_at is not null
        ${device ? sql`and gap_device=${device}` : sql``}
        and (${stale} or gap_status='off')
        and gap_notice is distinct from ${kind}
        and (gap_notice_at is null or gap_notice_at <= ${now - 3600000})
      returning id, gap_notice
    ) insert into partner_mail(agreement_id, kind, period, next_attempt)
      select id, gap_notice, ${now}, ${now} from pending on conflict do nothing`;
}

@Controller("api/device/protection")
export class ProtectionController {
  constructor(private readonly database: Database) {}

  private credential(header: string | undefined) {
    const token = /^Bearer ([0-9a-f-]{36})$/i.exec(header ?? "")?.[1];
    if (!token) throw new UnauthorizedException();
    return digest(token);
  }
  @Get() async permission(@Headers("authorization") header?: string) {
    const hash = this.credential(header);
    const result = await this.database.db.execute<{ enrolled: boolean; active: boolean }>(sql`
      select count(*) > 0 as enrolled, count(a.partner_gap_at) > 0 as active
        from devices d join account_agreements a on a.gap_device=d.id
        where a.gap_device=a.reporting_device and d.protection_digest=${hash} and a.status='Connected' and a.scope=${reportScope}
          and a.owner_gap_at is not null`);
    return result.rows[0];
  }

  @Post() async record(@Headers("authorization") header: string, @Body("status") status: unknown) {
    if (status !== "on" && status !== "off") throw new BadRequestException("Invalid protection status.");
    const hash = this.credential(header);
    return this.database.db.transaction(async (tx) => {
      const now = Date.now();
      const result = await tx.execute<{gap_device: string}>(sql`
        update account_agreements a set gap_seen_at=${now}, gap_status=${status},
          gap_notice=case when ${status}='on' then null else gap_notice end
        from devices d where a.gap_device=d.id and a.gap_device=a.reporting_device and d.protection_digest=${hash}
          and a.status='Connected' and a.scope=${reportScope}
          and a.owner_gap_at is not null and a.partner_gap_at is not null
        returning a.gap_device`);
      const device = result.rows[0];
      if (device && status === "off") await tx.execute(queueProtectionGaps(now, device.gap_device));
      return { saved: Boolean(device) };
    });
  }
}
