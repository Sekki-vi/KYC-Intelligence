import { redirect } from "next/navigation";
import { getToken } from "@/lib/session";
import CasesClient from "./CasesClient";

export default async function Home({
  searchParams,
}: {
  searchParams: Promise<{ mine?: string; error?: string }>;
}) {
  if (!(await getToken())) redirect("/auth/login");
  const sp = await searchParams;
  return <CasesClient mine={sp.mine === "1"} error={sp.error} />;
}
