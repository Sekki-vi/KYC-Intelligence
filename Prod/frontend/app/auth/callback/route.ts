import { NextResponse } from "next/server";
import { getConfig } from "@/lib/config";
import { getVerifier, setToken } from "@/lib/session";

export async function GET(req: Request) {
  const cfg = getConfig();
  const url = new URL(req.url);
  const code = url.searchParams.get("code");
  if (!code) return NextResponse.redirect(new URL("/?error=missing_code", url.origin));
  const verifier = await getVerifier();
  if (!verifier) return NextResponse.redirect(new URL("/?error=missing_verifier", url.origin));

  const res = await fetch(`${cfg.authHost}/oauth2/token`, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      client_id: cfg.clientId,
      code,
      redirect_uri: `${url.origin}/auth/callback`,
      code_verifier: verifier,
    }),
  });
  if (!res.ok) return NextResponse.redirect(new URL("/?error=token_exchange", url.origin));
  const data = (await res.json()) as { id_token: string };
  await setToken(data.id_token);
  return NextResponse.redirect(new URL("/", url.origin));
}
