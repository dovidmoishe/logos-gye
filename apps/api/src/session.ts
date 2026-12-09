import { createHash } from "node:crypto";

export const sessionLifetime = 30 * 86400_000;
export const digest = (value: string) =>
  createHash("sha256").update(value).digest("hex");
// This namespace can never match the hex digest accepted for an account login.
export const legacyResolverSession = (token: string) => "dns:" + digest(token);
export const sessionCookie = {
  httpOnly: true,
  sameSite: "strict" as const,
  path: "/api/account",
  secure: process.env.COOKIE_SECURE === "true",
};

export const readingIdentityDigest = (id: string) =>
  digest("deleted-reading-identity:" + id.toLowerCase());
