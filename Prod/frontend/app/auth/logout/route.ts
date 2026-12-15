import { NextResponse } from "next/server";
import { getConfig } from "@/lib/config";
import { clearSession } from "@/lib/session";

export async function POST(req: Request) {
  const cfg = getConfig();
  const origin = new URL(req.url).origin;
  await clearSession();
  const q = new URLSearchParams({
    client_id: cfg.clientId,
    logout_uri: origin,
  });
  return NextResponse.redirect(`${cfg.authHost}/logout?${q}`, 303);
}
