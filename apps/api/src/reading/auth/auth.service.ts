import { Inject, Injectable, UnauthorizedException } from '@nestjs/common';
import { and, eq, sql } from 'drizzle-orm';
import { digest, readingIdentityDigest } from "../../session";
import { accounts, deletedReadingIdentities } from '../../db/schema';

import { users } from '../../db/scripture';
import { DATABASE } from '../database';
import type { AppDatabase } from '../database';
import { SUPABASE_JWT_VERIFIER } from './auth.constants';
import type { AuthJwtPayload, AuthUser, JwtVerifier } from './auth.types';

@Injectable()
export class AuthService {
  constructor(
    @Inject(DATABASE) private readonly db: AppDatabase,
    @Inject(SUPABASE_JWT_VERIFIER) private readonly jwtVerifier: JwtVerifier,
  ) {}

  async authenticateBearerToken(authorization?: string): Promise<AuthUser> {
    const token = this.extractBearerToken(authorization);
    if (token.startsWith('logos_')) {
      const result = await this.db.execute(sql`
        select u.id,u.email from account_sessions s join users u on s.owner='supabase:' || u.id::text
        where s.digest=${digest(token)} and s.expires_at > ${Date.now()}
      `);
      if (!result.rows.length) throw new UnauthorizedException('Session expired. Sign in again.');
      return { id: String(result.rows[0].id), email: String(result.rows[0].email) };
    }
    const payload = await this.verifyToken(token);
    const userId = payload.sub;

    if (!userId || !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(userId)) {
      throw new UnauthorizedException('Auth token is missing a subject');
    }

    const email = this.getEmail(payload);
    const user = await this.upsertUser(userId.toLowerCase(), email);

    return { ...user, legacyExpiresAt: payload.exp };
  }

  private extractBearerToken(authorization?: string): string {
    if (!authorization) {
      throw new UnauthorizedException('Authorization bearer token is required');
    }

    const [scheme, token] = authorization.split(' ');

    if (scheme !== 'Bearer' || !token) {
      throw new UnauthorizedException('Authorization must be a Bearer token');
    }

    return token;
  }

  private async verifyToken(token: string): Promise<AuthJwtPayload> {
    return this.jwtVerifier.verify(token);
  }

  private getEmail(payload: AuthJwtPayload): string {
    const email = payload.email;

    if (typeof email === 'string' && email.length > 0) {
      return email;
    }

    throw new UnauthorizedException('Auth token is missing an email claim');
  }

  private async upsertUser(id: string, email: string): Promise<AuthUser> {
    const ownerId = 'supabase:' + id;
    const username = email.toLowerCase();
    return this.db.transaction(async tx => {
      await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${"reading:" + id}, 0))`);
      const [deleted] = await tx.select({ id: deletedReadingIdentities.digest })
        .from(deletedReadingIdentities).where(eq(deletedReadingIdentities.digest, readingIdentityDigest(id)));
      if (deleted) throw new UnauthorizedException('This account was deleted.');
      const [existing] = await tx.select({ id: users.id, email: users.email })
        .from(users).innerJoin(accounts, eq(accounts.id, ownerId))
        .where(and(eq(users.id, id), eq(users.email, email), eq(accounts.username, username), eq(users.nativeEmailIdentity, false)));
      if (existing) return existing;
      const [user] = await tx.insert(users).values({ id, email })
        .onConflictDoUpdate({ target: users.id, set: { email, nativeEmailIdentity: false, updatedAt: new Date() } })
        .returning({ id: users.id, email: users.email });
      await tx.insert(accounts).values({ id: ownerId, username, passwordHash: 'hosted' })
        .onConflictDoUpdate({ target: accounts.id, set: { username } });
      return user;
    });
  }
}
