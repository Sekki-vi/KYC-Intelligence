import { cookies } from "next/headers";

const TOKEN = "kyc_token";
const VERIFIER = "kyc_verifier";

export async function getToken(): Promise<string | undefined> {
  return (await cookies()).get(TOKEN)?.value;
}

export async function setToken(token: string) {
  (await cookies()).set(TOKEN, token, {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production",
    path: "/",
    maxAge: 60 * 60 * 12,
  });
}

export async function clearSession() {
  const jar = await cookies();
  jar.delete(TOKEN);
  jar.delete(VERIFIER);
}

export async function setVerifier(verifier: string) {
  (await cookies()).set(VERIFIER, verifier, {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production",
    path: "/",
    maxAge: 600,
  });
}

export async function getVerifier(): Promise<string | undefined> {
  return (await cookies()).get(VERIFIER)?.value;
}

export function claimsFromToken(token: string): { email?: string } {
  const payload = token.split(".")[1];
  const json = Buffer.from(payload.replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8");
  return JSON.parse(json);
}
