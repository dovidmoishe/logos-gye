import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  HttpException,
  HttpCode,
  Injectable,
  Logger,
  NotFoundException,
  Post,
  Req,
  Res,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { randomBytes, randomInt, timingSafeEqual } from "node:crypto";
import { sql, lt } from "drizzle-orm";
import type { Request, Response } from "express";
import { digest, legacyResolverSession, sessionCookie, sessionLifetime } from "./session";
import { Database } from "./db/connection";
import { loginChallenges, sessions } from "./db/schema";
import { partnerEmailTransport } from "./reporting/partner-email";
import { MailHealth } from "./reporting/mail-health";

const minute = 60_000;
function normalizeEmail(value: unknown) {
  const email = typeof value === "string" ? value.trim().toLowerCase() : "";
  if (
    email.length > 254 ||
    !/^[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(email)
  )
    throw new BadRequestException("Enter a valid email address.");
  return email;
}
const invalidCode = () =>
  new UnauthorizedException(
    "Invalid or expired code. Request a new code if needed.",
  );

@Injectable()
export class SignInMail {
  constructor(private readonly health: MailHealth) {}

  async send(email: string, code: string) {
    const from = process.env.PARTNER_MAIL_FROM;
    const key = process.env.SENVIOK_API_KEY;
    const message = {
      to: email,
      subject: "Your Logos sign-in code",
      text: `Your Logos sign-in code:\n\n${code}\n\nIt expires in 10 minutes. If you didn’t request it, you can ignore this email.`,
      html: [
        "<p>Your Logos sign-in code</p>",
        `<p style="font-size:28px;font-weight:bold;letter-spacing:3px">${code}</p>`,
        "<p>It expires in 10 minutes. If you didn’t request it, you can ignore this email.</p>",
      ].join(""),
    };
    try {
      if (!from) throw Error();
      const transport = partnerEmailTransport(from, key, process.env.PARTNER_SMTP_URL);
      if (!transport) throw Error();
      try {
        await this.health.send(() => transport.send({
          ...message,
          messageId: randomBytes(16).toString("hex") + "@withlogos.app",
        }));
      } finally {
        transport.close();
      }
    } catch {
      Logger.warn("Sign-in email delivery failed.", SignInMail.name);
      throw new ServiceUnavailableException(
        "Email delivery is unavailable. Please try again shortly.",
      );
    }
  }
}

@Controller("api/auth")
export class EmailAuthController {
  private nextCleanup = 0;
  constructor(
    private readonly database: Database,
    private readonly mail: SignInMail,
  ) {}

  private async clearExpired(now: number) {
    if (now < this.nextCleanup) return;
    this.nextCleanup = now + 60 * minute;
    await this.database.db
      .delete(loginChallenges)
      .where(lt(loginChallenges.sentAt, now - 86400_000));
    await this.database.db.delete(sessions).where(lt(sessions.expiresAt, now));
  }

  @Post("otp")
  @HttpCode(200)
  async request(@Body("email") input: unknown) {
    const email = normalizeEmail(input);
    const challenge = randomBytes(32).toString("base64url");
    const challengeHash = digest(challenge);
    const code = randomInt(1_000_000).toString().padStart(6, "0");
    const codeHash = digest(challenge + code);
    const now = Date.now();
    await this.clearExpired(now);
    const hourAgo = now - 60 * minute;
    const result = await this.database.db.transaction(async (tx) => {
      await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${"login:" + email}, 0))`);
      return tx.execute(sql`
      insert into login_challenges(email,challenge_hash,code_hash,sent_at,window_start,sends,attempts)
      values (${email},${challengeHash},${codeHash},${now},${now},1,0)
      on conflict (email) do update set challenge_hash=excluded.challenge_hash, code_hash=excluded.code_hash,
        sent_at=excluded.sent_at, attempts=0,
        sends=case when login_challenges.window_start <= ${hourAgo} then 1 else login_challenges.sends+1 end,
        window_start=case when login_challenges.window_start <= ${hourAgo} then excluded.sent_at else login_challenges.window_start end
      where login_challenges.sent_at <= ${now - minute} and (login_challenges.window_start <= ${hourAgo} or login_challenges.sends < 5)
    `);
    });
    if (!result.rowCount)
      throw new HttpException(
        "Please wait before requesting another code.",
        429,
      );
    await this.mail.send(email, code);
    return { challenge };
  }

  @Post("verify")
  @HttpCode(200)
  async verify(
    @Body() body: Record<string, unknown>,
    @Res({ passthrough: true }) res: Response,
  ) {
    const email = normalizeEmail(body?.email);
    const { challenge, token } = body;
    if (
      typeof challenge !== "string" ||
      !/^[\w-]{43}$/.test(challenge) ||
      typeof token !== "string" ||
      // Existing eight-digit challenges can finish during their ten-minute lifetime.
      !/^(?:\d{6}|\d{8})$/.test(token)
    )
      throw invalidCode();
    const now = Date.now();
    const session = await this.database.db.transaction(async (tx) => {
      await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${"login:" + email}, 0))`);
      // UPDATE locks the challenge. Wrong guesses commit and concurrent verification has one winner.
      const attempt = await tx.execute(sql`
        update login_challenges set attempts=attempts+1 where email=${email}
        and challenge_hash=${digest(challenge)} and sent_at > ${now - 10 * minute}
        and attempts < 5 returning code_hash
      `);
      const stored = attempt.rows[0]?.code_hash;
      if (
        typeof stored !== "string" ||
        !timingSafeEqual(
          Buffer.from(stored),
          Buffer.from(digest(challenge + token)),
        )
      )
        return null;
      await tx.execute(
        sql`update login_challenges set attempts=5,code_hash='' where email=${email}`,
      );
      const existing = await tx.execute(
        sql`select id,email from users where lower(email)=${email} limit 2`,
      );
      if (existing.rows.length > 1)
        throw new ConflictException(
          "This email matches multiple profiles. Contact Logos support.",
        );
      if (!existing.rows.length && body.existingOnly === true) return "missing" as const;
      const user =
        existing.rows[0] ??
        (
          await tx.execute(
            sql`insert into users(email,native_email_identity) values(${email},true) returning id,email`,
          )
        ).rows[0];
      // Keep the existing owner namespace so agreements and devices retain their foreign keys.
      const owner = "supabase:" + user.id;
      await tx.execute(
        sql`insert into accounts(id,username,password_hash) values(${owner},${email},'email-only') on conflict (id) do nothing`,
      );
      const secret = "logos_" + randomBytes(32).toString("base64url");
      await tx
        .insert(sessions)
        .values({
          owner,
          digest: digest(secret),
          expiresAt: now + sessionLifetime,
        });
      return {
        access_token: secret,
        expires_at: Math.floor((now + sessionLifetime) / 1000),
        user: { id: user.id, email },
      };
    });
    if (session === "missing") throw new NotFoundException("No Logos account uses this email.");
    if (!session) throw invalidCode();
    if (body.client === "web") {
      res.cookie("logos_session", session.access_token, {
        ...sessionCookie,
        maxAge: sessionLifetime,
      });
      return { user: session.user };
    }
    return session;
  }

  @Post("logout")
  @HttpCode(204)
  async logout(@Req() req: Request) {
    const token = req.headers.authorization?.match(
      /^Bearer ([^\s]+)$/,
    )?.[1];
    if (token)
      await this.database.pool.query(
        "delete from account_sessions where digest=$1",
        [token.startsWith("logos_") ? digest(token) : legacyResolverSession(token)],
      );
  }
}
