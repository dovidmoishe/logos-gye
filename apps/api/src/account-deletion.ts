import {
  BadRequestException,
  Body,
  Controller,
  HttpCode,
  Injectable,
  Post,
  Req,
  Res,
  ServiceUnavailableException,
} from "@nestjs/common";
import { eq, sql } from "drizzle-orm";
import type { Request, Response } from "express";
import { AccountService } from "./accounts";
import { Database } from "./db/connection";
import { accounts, deletedReadingIdentities } from "./db/schema";
import { users } from "./db/scripture";
import { readingIdentityDigest, sessionCookie } from "./session";

@Injectable()
export class LegacyAuthDeletion {
  async remove(subject: string) {
    const origin = process.env.SUPABASE_URL;
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const unavailable = () => new ServiceUnavailableException(
      "Account deletion is temporarily unavailable. Please try again later.",
    );
    if (!origin || !key) throw unavailable();

    try {
      const endpoint = new URL("/auth/v1/admin/users/" + encodeURIComponent(subject), origin);
      const response = await fetch(endpoint, {
        method: "DELETE",
        headers: { apikey: key, Authorization: "Bearer " + key },
        redirect: "error",
        signal: AbortSignal.timeout(7000),
      });
      if (response.ok) return;
      if (response.status === 404) {
        const data: unknown = await response.json();
        if (typeof data === "object" && data !== null &&
            "error_code" in data && data.error_code === "user_not_found") return;
      }
    } catch {
      // Provider responses can contain private account information.
    }
    throw unavailable();
  }
}

@Controller("api/account")
export class AccountDeletionController {
  constructor(
    private readonly account: AccountService,
    private readonly database: Database,
    private readonly legacy: LegacyAuthDeletion,
  ) {}

  @Post("delete")
  @HttpCode(204)
  async remove(
    @Req() request: Request,
    @Body("confirmation") confirmation: unknown,
    @Res({ passthrough: true }) response: Response,
  ) {
    if (confirmation !== "DELETE") {
      throw new BadRequestException("Confirm that you want to delete your Logos account.");
    }
    const owner = await this.account.owner(request);
    await this.database.db.transaction(async (tx) => {
      // Pair with OTP verification so a pending code cannot recreate a deleted account.
      await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${"login:" + owner.username}, 0))`);
      const subject = owner.id.startsWith("supabase:") ? owner.id.slice("supabase:".length) : null;
      if (subject) {
        // Pair with legacy JWT authentication. Former JWTs cannot recreate deleted subjects.
        await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${"reading:" + subject}, 0))`);
      }
      const [account] = await tx.select().from(accounts).where(eq(accounts.id, owner.id)).for("update");
      if (!account) return;
      if (subject) {
        const [reader] = await tx.select({ native: users.nativeEmailIdentity })
          .from(users).where(eq(users.id, subject));
        if (!reader?.native) await this.legacy.remove(subject);
        await tx.insert(deletedReadingIdentities).values({ digest: readingIdentityDigest(subject) })
          .onConflictDoNothing();
        await tx.delete(users).where(eq(users.id, subject));
      }
      // Include email invitations sent before the recipient activated an account.
      await tx.execute(sql`delete from account_agreements where recipient is null and invite_address=${account.username}`);
      await tx.execute(sql`delete from login_challenges where email=${account.username}`);
      await tx.execute(sql`delete from waitlist where email=${account.username}`);
      await tx.delete(accounts).where(eq(accounts.id, account.id));
    });
    response.clearCookie("logos_session", sessionCookie);
  }
}
