import { redirect } from "next/navigation";
import { getToken } from "@/lib/session";
import ClientsClient from "./ClientsClient";

export default async function ClientsPage() {
  if (!(await getToken())) redirect("/auth/login");
  return <ClientsClient />;
}
