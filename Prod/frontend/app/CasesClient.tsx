"use client";

import { FormEvent, useEffect, useState } from "react";
import Link from "next/link";
import { api } from "@/lib/api";

type CaseRow = {
  sk: string;
  name: string;
  client_name: string;
  status: string;
  analyst: string;
  updated_at: string;
};
type Client = { sk: string; name: string };

export default function CasesClient({ mine, error }: { mine: boolean; error?: string }) {
  const [rows, setRows] = useState<CaseRow[]>([]);
  const [clients, setClients] = useState<Client[]>([]);
  const [err, setErr] = useState(error || "");

  async function load() {
    const [cases, cls] = await Promise.all([
      api<CaseRow[]>("GET", `/cases${mine ? "?mine=1" : ""}`),
      api<Client[]>("GET", "/clients"),
    ]);
    setRows(cases);
    setClients(cls);
  }

  useEffect(() => {
    load().catch((e) => setErr(e.message));
  }, [mine]);

  async function onCreate(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    try {
      const c = await api<CaseRow>("POST", "/cases", {
        client_id: fd.get("client_id"),
        name: fd.get("name"),
      });
      window.location.href = `/cases/${c.sk}`;
    } catch (ex) {
      setErr((ex as Error).message);
    }
  }

  return (
    <>
      <div className="card">
        <h2>Cases</h2>
        <p>
          <Link href="/">All</Link> | <Link href="/?mine=1">Mine</Link>
        </p>
        {err ? <p className="error">{err}</p> : null}
        <table>
          <thead>
            <tr>
              <th>Case</th>
              <th>Client</th>
              <th>Status</th>
              <th>Analyst</th>
              <th>Updated</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((c) => (
              <tr key={c.sk}>
                <td>
                  <Link href={`/cases/${c.sk}`}>{c.name}</Link>
                </td>
                <td>{c.client_name}</td>
                <td>
                  <span className="badge">{c.status?.replaceAll("_", " ")}</span>
                </td>
                <td>{c.analyst}</td>
                <td>{c.updated_at}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="card">
        <h2>New case</h2>
        <form onSubmit={onCreate}>
          <select name="client_id" required>
            {clients.length === 0 ? <option value="">Create a client first</option> : null}
            {clients.map((c) => (
              <option key={c.sk} value={c.sk}>
                {c.name}
              </option>
            ))}
          </select>
          <input name="name" placeholder="Case name" required />
          <button type="submit">Create</button>
        </form>
      </div>
    </>
  );
}
