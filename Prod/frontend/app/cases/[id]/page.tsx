import { redirect } from "next/navigation";
import { getToken } from "@/lib/session";
import CaseClient from "./CaseClient";

export default async function CasePage({ params }: { params: Promise<{ id: string }> }) {
  if (!(await getToken())) redirect("/auth/login");
  const { id } = await params;
  return <CaseClient id={id} />;
}
