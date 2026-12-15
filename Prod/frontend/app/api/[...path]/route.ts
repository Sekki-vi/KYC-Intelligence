import { NextRequest, NextResponse } from "next/server";
import https from "https";
import { getConfig } from "@/lib/config";
import { getToken } from "@/lib/session";

export const runtime = "nodejs";

async function proxy(req: NextRequest, path: string[]) {
  const cfg = getConfig();
  const token = await getToken();
  if (!token) return NextResponse.json({ error: "Unauthorized" }, { status: 401 });

  const search = req.nextUrl.search || "";
  const apiPath = `/${cfg.stage}/api/${path.join("/")}${search}`;
  const headers: Record<string, string> = {
    Authorization: token.startsWith("Bearer ") ? token : `Bearer ${token}`,
  };
  const contentType = req.headers.get("content-type");
  if (contentType) headers["content-type"] = contentType;

  const body = ["GET", "HEAD"].includes(req.method) ? undefined : Buffer.from(await req.arrayBuffer());

  const result = await new Promise<{ status: number; headers: Record<string, string>; body: Buffer }>((resolve, reject) => {
    const upstream = https.request(
      { host: cfg.apiHost, path: apiPath, method: req.method, headers },
      (up) => {
        const chunks: Buffer[] = [];
        up.on("data", (c) => chunks.push(c));
        up.on("end", () =>
          resolve({
            status: up.statusCode || 502,
            headers: { "content-type": up.headers["content-type"] || "application/json" },
            body: Buffer.concat(chunks),
          })
        );
      }
    );
    upstream.on("error", reject);
    if (body) upstream.write(body);
    upstream.end();
  });

  return new NextResponse(result.body, { status: result.status, headers: result.headers });
}

type Ctx = { params: Promise<{ path: string[] }> };

export async function GET(req: NextRequest, ctx: Ctx) {
  return proxy(req, (await ctx.params).path);
}
export async function POST(req: NextRequest, ctx: Ctx) {
  return proxy(req, (await ctx.params).path);
}
export async function PUT(req: NextRequest, ctx: Ctx) {
  return proxy(req, (await ctx.params).path);
}
export async function DELETE(req: NextRequest, ctx: Ctx) {
  return proxy(req, (await ctx.params).path);
}
