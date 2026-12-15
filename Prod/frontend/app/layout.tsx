import type { ReactNode } from "react";
import Link from "next/link";
import { claimsFromToken, getToken } from "@/lib/session";
import "./globals.css";

export const metadata = {
  title: "KYC Agentic Intelligence",
};

export default async function RootLayout({ children }: { children: ReactNode }) {
  const token = await getToken();
  const email = token ? claimsFromToken(token).email : undefined;

  return (
    <html lang="en">
      <body>
        {email ? (
          <header>
            <strong>KYC Agentic Intelligence</strong>
            <nav>
              <Link href="/">Cases</Link>
              <Link href="/clients">Clients</Link>
            </nav>
            <span>{email}</span>
            <form action="/auth/logout" method="post">
              <button type="submit" className="secondary">Sign out</button>
            </form>
          </header>
        ) : null}
        <main>{children}</main>
      </body>
    </html>
  );
}
