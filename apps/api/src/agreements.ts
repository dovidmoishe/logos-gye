import {
  BadRequestException,
  Body,
  ConflictException,
  HttpException,
  Controller,
  Get,
  Injectable,
  NotFoundException,
  Param,
  Patch,
  Post,
  Req,
} from "@nestjs/common";
import { and, desc, eq, gt, inArray, isNull, lte, or, sql } from "drizzle-orm";
import { alias } from "drizzle-orm/pg-core";
import type { Request } from "express";
import { randomUUID } from "node:crypto";
import { AccountService } from "./accounts";
import { Database } from "./db/connection";
import {
  accounts, devices,
  agreements,
  partnerMail,
  reportingSources,
  weeklyReports,
} from "./db/schema";

import { digest } from "./session";
import { isMailbox } from "./reporting/mail";
import { day, week, monday, reportScope as scope } from "./reporting/week";

type Party = { id: string; username: string };
function addressedTo(party: Party) {
  return or(
    eq(agreements.recipient, party.id),
    and(
      isNull(agreements.recipient),
      eq(agreements.status, "Pending"),
      eq(agreements.inviteAddress, party.username),
    ),
  );
}
@Injectable()
export class Agreements {
  constructor(private readonly database: Database) {}
  private get db() {
    return this.database.db;
  }
  private async expire(user: Party) {
    await this.db
      .update(agreements)
      .set({ status: "Expired" })
      .where(
        and(
          or(eq(agreements.owner, user.id), addressedTo(user)),
          eq(agreements.status, "Pending"),
          lte(agreements.expiresAt, Date.now()),
        ),
      );
  }
  async list(user: Party) {
    await this.expire(user);
    const owner = alias(accounts, "sender"),
      recipient = alias(accounts, "receiver");
    return this.db
      .select({
        id: agreements.id,
        owner: owner.username,
        reportingDeviceId: agreements.reportingDevice,
        reportingDeviceName: sql<string | null>`case when ${devices.id} is not null then ${devices.name} || ' · ' || right(${devices.id}, 6) end`,
        needsRenewal: sql<boolean>`(${agreements.reportingDevice} is null or
          (${agreements.recipient} is not null and ${recipient.username} <> ${agreements.inviteAddress}))`,
        canShareBack: sql<boolean>`(${agreements.recipient} = ${user.id} and ${agreements.status} = 'Connected'
          and exists (select 1 from devices where owner=${user.id} and (installation_id is not null or credential_digest is not null))) is true`,
        recipient: sql<string>`coalesce(${recipient.username}, ${agreements.inviteAddress})`,
        createdAt: agreements.createdAt,
        ownerGap: sql<boolean>`${agreements.ownerGapAt} is not null`,
        partnerGap: sql<boolean>`${agreements.partnerGapAt} is not null`,
        ownerAlerts: sql<boolean>`${agreements.ownerAlertsAt} is not null`,
        partnerAlerts: sql<boolean>`${agreements.partnerAlertsAt} is not null`,
        status: agreements.status,
        scope: agreements.scope,
        expiresAt: agreements.expiresAt,
      })
      .from(agreements)
      .innerJoin(owner, eq(owner.id, agreements.owner))
      .leftJoin(recipient, eq(recipient.id, agreements.recipient))
      .leftJoin(devices, eq(devices.id, agreements.reportingDevice))
      .where(or(eq(agreements.owner, user.id), addressedTo(user)))
      .orderBy(desc(agreements.createdAt));
  }
  async shareBack(user: Party, id: string, acceptedScope: unknown, deviceId: unknown) {
    const [source] = await this.db.select({ username: accounts.username })
      .from(agreements).innerJoin(accounts, eq(accounts.id, agreements.owner))
      .where(and(eq(agreements.id, id), eq(agreements.recipient, user.id),
        eq(agreements.status, "Connected"), eq(agreements.scope, scope)));
    if (!source) throw new NotFoundException("This partner connection is unavailable.");
    return this.invite(user, source.username, acceptedScope, deviceId, id);
  }
  async invite(user: Party, username: unknown, acceptedScope: unknown, deviceId: unknown, reverseOf?: string) {
    if (acceptedScope !== scope || typeof username !== "string")
      throw new BadRequestException(
        "Confirm the weekly report scope and enter a partner username.",
      );
    const address = username.trim().toLowerCase();
    if (!address || address.length > 254)
      throw new BadRequestException("Enter a partner email or pilot username.");
    const [recipient] = await this.db
      .select({ id: accounts.id })
      .from(accounts)
      .where(eq(accounts.username, address));
    if (!recipient && !isMailbox(address))
      throw new NotFoundException("Partner account unavailable.");
    if (recipient?.id === user.id)
      throw new BadRequestException("Choose another account.");
    if (typeof deviceId !== "string" || !deviceId)
      throw new BadRequestException("Connect your phone and choose it for this report.");
    await this.expire(user);
    const now = Date.now();
    await this.db.transaction(async (tx) => {
      // Serialize the per-sender invitation budget across API instances.
      await tx
        .select({ id: accounts.id })
        .from(accounts)
        .where(eq(accounts.id, user.id))
        .for("update");
      if (reverseOf) {
        const original = await tx.execute(sql`
          select 1 from account_agreements where id=${reverseOf} and recipient=${user.id}
            and owner=${recipient?.id ?? ""} and status='Connected' and scope=${scope} for share
        `);
        if (!original.rowCount) throw new NotFoundException("This partner connection is unavailable.");
      }
      const device = await tx.execute(sql`
        select 1 from devices where id=${deviceId} and owner=${user.id}
          and (installation_id is not null or credential_digest is not null) for share
      `);
      if (!device.rowCount) throw new BadRequestException("Connect your phone and choose it for this report.");
      const renewed = await tx.execute<{ id: string }>(sql`
        update account_agreements set status='Revoked',
          owner_gap_at=null, partner_gap_at=null, gap_device=null, gap_seen_at=null,
          gap_status=null, gap_notice=null, gap_notice_at=null,
          owner_alerts_at=null, partner_alerts_at=null, last_alert_at=null
        where owner=${user.id} and scope=${scope} and status in ('Pending','Connected')
          and (invite_address=${address} or recipient=${recipient?.id ?? null})
          and (reporting_device is null or invite_address<>${address})
        returning id
      `);
      const retired = renewed.rows.map(({ id }) => id);
      if (retired.length) {
        await tx.delete(partnerMail).where(inArray(partnerMail.agreementId, retired));
        await tx.delete(reportingSources).where(inArray(reportingSources.agreementId, retired));
      }
      const [recent] = await tx
        .select({ count: sql<number>`count(*)::int` })
        .from(agreements)
        .where(
          and(
            eq(agreements.owner, user.id),
            gt(agreements.createdAt, now - 3600000),
          ),
        );
      if (recent.count >= 20)
        throw new HttpException("Try inviting more partners later.", 429);
      const [created] = await tx
        .insert(agreements)
        .values({
          id: randomUUID(),
          owner: user.id,
          recipient: recipient?.id ?? null,
          inviteAddress: address,
          reportingDevice: deviceId,
          status: "Pending",
          scope,
          createdAt: now,
          expiresAt: now + week,
        })
        .onConflictDoNothing()
        .returning({ id: agreements.id });
      if (!created)
        throw new ConflictException(
          "An active invitation or connection already exists.",
        );
      if (isMailbox(address)) {
        await tx
          .insert(partnerMail)
          .values({
            agreementId: created.id,
            kind: "invitation",
            period: 0,
            nextAttempt: now,
          });
      }
    });
    return this.list(user);
  }
  async setAlerts(user: Party, id: string, enabled: unknown) {
    if (typeof enabled !== "boolean")
      throw new BadRequestException("Choose a check-in email preference.");
    await this.db.transaction(async (tx) => {
      const [a] = await tx
        .select()
        .from(agreements)
        .where(
          and(
            eq(agreements.id, id),
            eq(agreements.status, "Connected"),
            eq(agreements.scope, scope),
            or(
              eq(agreements.owner, user.id),
              eq(agreements.recipient, user.id),
            ),
          ),
        )
        .for("update");
      if (!a) throw new NotFoundException("Agreement unavailable.");
      if (enabled && !a.reportingDevice) throw new BadRequestException("Renew the agreement with a designated phone first.");
      if (enabled && !isMailbox(a.inviteAddress))
        throw new BadRequestException(
          "An email address is required for check-in emails.",
        );
      const field = a.owner === user.id ? "ownerAlertsAt" : "partnerAlertsAt";
      if (Boolean(a[field]) === enabled) return;
      await tx
        .update(agreements)
        .set({ [field]: enabled ? Date.now() : null })
        .where(eq(agreements.id, id));
      if (!enabled) {
        await tx
          .delete(partnerMail)
          .where(
            and(
              eq(partnerMail.agreementId, id),
              eq(partnerMail.kind, "check-in"),
            ),
          );
      }
    });
    return this.list(user);
  }

  async setGapAlerts(user: Party, id: string, enabled: unknown, installation?: unknown, token?: unknown) {
    if (typeof enabled !== "boolean") throw new BadRequestException("Choose a protection-gap preference.");
    await this.db.transaction(async (tx) => {
      const [installationDevice] = enabled && typeof installation === "string"
        ? await tx.select({ id: devices.id }).from(devices)
          .where(and(eq(devices.owner, user.id), eq(devices.installationId, installation))).for("update")
        : [];
      const [row] = await tx.select().from(agreements).where(and(eq(agreements.id, id),
        eq(agreements.status, "Connected"), eq(agreements.scope, scope),
        or(eq(agreements.owner, user.id), eq(agreements.recipient, user.id)))).for("update");
      if (!row) throw new NotFoundException("Agreement unavailable.");
      if (enabled && !row.reportingDevice) throw new BadRequestException("Renew the agreement with a designated phone first.");
      if (enabled && !isMailbox(row.inviteAddress)) throw new BadRequestException("An email address is required.");
      const owner = row.owner === user.id;
      const field = owner ? "ownerGapAt" : "partnerGapAt";
      if ((row[field] != null) === enabled) return;
      let gapDevice = row.gapDevice;
      if (owner && enabled) {
        if (typeof token !== "string" || !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(token))
          throw new BadRequestException("Enable gap emails on the phone you want to monitor.");
        if (!installationDevice || installationDevice.id !== row.reportingDevice)
          throw new BadRequestException("Enable gap emails on the phone named in this agreement.");
        await tx.update(devices).set({ protectionDigest: digest(token) })
          .where(eq(devices.id, installationDevice.id));
        gapDevice = installationDevice.id;
      }
      await tx.update(agreements).set({ [field]: enabled ? Date.now() : null,
        gapDevice: owner && !enabled ? null : gapDevice, gapSeenAt: null, gapStatus: null,
        gapNotice: null, gapNoticeAt: null }).where(eq(agreements.id, id));
      await tx.delete(partnerMail).where(and(eq(partnerMail.agreementId, id),
        inArray(partnerMail.kind, ["protection-off", "protection-unknown"])));
    });
    return this.list(user);
  }

  async liveReport(user: Party, id: string) {
    const start = monday(Date.now());
    const {
      rows: [row],
    } = await this.database.pool.query(
      `
      select (a.reporting_device is not null and (a.owner=$2 or (a.owner_alerts_at is not null and a.partner_alerts_at is not null))) as enabled,
        s.agreement_id is not null as bound,
        (select count(*)::int from (
          select occurred_at - lag(occurred_at) over(partition by domain_key order by occurred_at) as gap
          from agreement_live_blocks where agreement_id=a.id and occurred_at >= $3
            and (a.owner=$2 or (occurred_at>=a.owner_alerts_at and occurred_at>=a.partner_alerts_at))
        ) events where gap is null or gap>300000) as groups
      from account_agreements a left join agreement_reporting_sources s on s.agreement_id=a.id and s.device_id=a.reporting_device
      where a.id=$1 and (a.owner=$2 or a.recipient=$2) and a.status='Connected' and a.scope=$4`,
      [id, user.id, start, scope],
    );
    if (!row) throw new NotFoundException("Agreement unavailable.");
    if (!row.enabled) return { status: "off", groupedRequests: null };
    // Missing observations are unknown until the source supplies a covered week.
    return {
      status: row.groups
        ? "observed"
        : row.bound
          ? "awaiting_events"
          : "awaiting_source",
      groupedRequests: row.groups || null,
    };
  }
  async weeklyReport(user: Party, id: string) {
    const currentMonday = monday(Date.now());
    const weekStart = currentMonday - week;
    const [row] = await this.db
      .select({
        acceptedAt: agreements.acceptedAt,
        count: weeklyReports.groupedRequests,
        hours: weeklyReports.observedHours,
      })
      .from(agreements)
      .leftJoin(
        weeklyReports,
        and(
          eq(agreements.id, weeklyReports.agreementId),
          eq(weeklyReports.weekStart, weekStart),
          lte(agreements.acceptedAt, weekStart),
        ),
      )
      .where(
        and(
          eq(agreements.id, id),
          eq(agreements.scope, scope),
          eq(agreements.status, "Connected"),
          or(eq(agreements.owner, user.id), eq(agreements.recipient, user.id)),
        ),
      );
    if (!row) throw new NotFoundException("Weekly report unavailable.");
    if (row.acceptedAt == null || row.acceptedAt > weekStart) {
      const firstWeek =
        Math.ceil(((row.acceptedAt ?? Date.now()) - 4 * day) / week) * week +
        4 * day;
      return {
        status: "awaiting_first_week",
        weekStart: firstWeek,
        weekEnd: firstWeek + week,
        groupedRequests: null,
      };
    }
    if (row.hours != null) {
      // Older clients understand "unavailable" and never present observations as a complete total.
      return {
        status: "unavailable", weekStart, weekEnd: currentMonday, groupedRequests: null,
        observations: {
          coverage: row.hours === 168 ? "sampled_each_hour" : row.hours || row.count ? "gaps" : "unknown",
          groupedRequests: row.hours || row.count ? row.count : null,
        },
      };
    }
    return {
      status: row.count == null ? "unavailable" : "available",
      weekStart,
      weekEnd: currentMonday,
      groupedRequests: row.count,
    };
  }
  async respond(
    user: Party,
    id: string,
    action: unknown,
    acceptedScope: unknown,
    deviceId?: unknown,
  ) {
    if (action !== "accept" && action !== "decline" && action !== "revoke")
      throw new BadRequestException();
    if (action === "accept" && (acceptedScope !== scope || typeof deviceId !== "string" || !deviceId))
      throw new BadRequestException("Review the agreement before accepting.");
    await this.expire(user);
    const permitted =
      action === "revoke"
        ? or(
            eq(agreements.owner, user.id),
            and(
              eq(agreements.recipient, user.id),
              eq(agreements.status, "Connected"),
            ),
          )
        : addressedTo(user);
    const eligible =
      action === "revoke"
        ? inArray(agreements.status, ["Pending", "Connected"])
        : and(
            eq(agreements.status, "Pending"),
            gt(agreements.expiresAt, Date.now()),
            action === "accept" ? and(
              eq(agreements.inviteAddress, user.username),
              eq(agreements.reportingDevice, typeof deviceId === "string" ? deviceId : ""),
            ) : undefined,
          );
    await this.db.transaction(async (tx) => {
      const changed = await tx
        .update(agreements)
        .set({
          ...(action === "revoke" ? { gapDevice: null, ownerGapAt: null, partnerGapAt: null, gapSeenAt: null, gapNotice: null, gapNoticeAt: null, gapStatus: null } : { recipient: user.id }),
          ...(action === "accept" ? { acceptedAt: Date.now() } : {}),
          status:
            action === "accept"
              ? "Connected"
              : action === "decline"
                ? "Declined"
                : "Revoked",
        })
        .where(
          and(
            eq(agreements.id, id),
            eq(agreements.scope, scope),
            permitted,
            eligible,
          ),
        )
        .returning({ id: agreements.id });
      if (!changed.length)
        throw new NotFoundException("Agreement unavailable for this action.");
      await tx.delete(partnerMail).where(eq(partnerMail.agreementId, id));
      if (action === "revoke") {
        await tx
          .delete(reportingSources)
          .where(eq(reportingSources.agreementId, id));
        await tx.delete(weeklyReports).where(eq(weeklyReports.agreementId, id));
      }
    });
    return this.list(user);
  }
}
@Controller("api/account/agreements")
export class AgreementsController {
  constructor(
    private readonly accounts: AccountService,
    private readonly agreements: Agreements,
  ) {}
  @Get() async list(@Req() req: Request) {
    return this.agreements.list(await this.accounts.owner(req));
  }
  @Patch(":id/alerts") async alerts(
    @Req() req: Request,
    @Param("id") id: string,
    @Body("enabled") enabled: unknown,
  ) {
    return this.agreements.setAlerts(
      await this.accounts.owner(req),
      id,
      enabled,
    );
  }
  @Patch(":id/protection-gaps") async gaps(@Req() req: Request, @Param("id") id: string,
    @Body() body: Record<string, unknown>) {
    return this.agreements.setGapAlerts(await this.accounts.owner(req), id, body.enabled, body.installation, body.token);
  }
  @Get(":id/activity") async activity(
    @Req() req: Request,
    @Param("id") id: string,
  ) {
    return this.agreements.liveReport(await this.accounts.owner(req), id);
  }
  @Get(":id/report") async report(
    @Req() req: Request,
    @Param("id") id: string,
  ) {
    return this.agreements.weeklyReport(await this.accounts.owner(req), id);
  }
  @Post(":id/share-back") async shareBack(@Req() req: Request, @Param("id") id: string, @Body("scope") scope: unknown, @Body("deviceId") deviceId: unknown) {
    return this.agreements.shareBack(await this.accounts.owner(req), id, scope, deviceId);
  }
  @Post() async invite(
    @Req() req: Request,
    @Body("username") username: unknown,
    @Body("scope") scope: unknown,
    @Body("deviceId") deviceId: unknown,
  ) {
    return this.agreements.invite(
      await this.accounts.owner(req),
      username,
      scope,
      deviceId,
    );
  }
  @Patch(":id") async respond(
    @Req() req: Request,
    @Param("id") id: string,
    @Body("action") action: unknown,
    @Body("scope") scope: unknown,
    @Body("deviceId") deviceId: unknown,
  ) {
    return this.agreements.respond(
      await this.accounts.owner(req),
      id,
      action,
      scope,
      deviceId,
    );
  }
}
