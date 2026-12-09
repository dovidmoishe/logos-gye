export type AuthUser = {
  email: string;
  id: string;
  legacyExpiresAt?: number;
};

export type AuthJwtPayload = {
  email?: unknown;
  exp?: number;
  sub?: string;
  user_metadata?: unknown;
};

export type RequestWithUser = {
  user?: AuthUser;
};

export type JwtVerifier = {
  verify(token: string): Promise<AuthJwtPayload>;
};
