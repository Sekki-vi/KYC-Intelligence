import { NextResponse } from "next/server";
import crypto from "crypto";
import { getConfig } from "@/lib/config";
import { setVerifier } from "@/lib/session";

function b64url(buf: Buffer) {
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export async function GET(req: Request) {
  const cfg = getConfig();
  const origin = new URL(req.url).origin;
  const verifier = b64url(crypto.randomBytes(32));
  const challenge = b64url(crypto.createHash("sha256").update(verifier).digest());
  await setVerifier(verifier);
  const q = new URLSearchParams({
    response_type: "code",
    client_id: cfg.clientId,
    redirect_uri: `${origin}/auth/callback`,
    scope: "openid email",
    code_challenge: challenge,
    code_challenge_method: "S256",
  });
  return NextResponse.redirect(`${cfg.authHost}/oauth2/authorize?${q}`);
}
