"use client";

import { FormEvent, useEffect, useState } from "react";
import { api } from "@/lib/api";

type Client = { sk: string; name: string; email: string };

export default function ClientsClient() {
  const [rows, setRows] = useState<Client[]>([]);
  const [err, setErr] = useState("");

  async function load() {
    setRows(await api<Client[]>("GET", "/clients"));
  }

  useEffect(() => {
    load().catch((e) => setErr(e.message));
  }, []);

  async function onCreate(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    try {
      await api("POST", "/clients", { name: fd.get("name"), email: fd.get("email") });
      e.currentTarget.reset();
      await load();
    } catch (ex) {
      setErr((ex as Error).message);
    }
  }

  async function onDelete(id: string) {
    await api("DELETE", `/clients/${id}`);
    await load();
  }

  return (
    <>
      <div className="card">
        <h2>Clients</h2>
        {err ? <p className="error">{err}</p> : null}
        <table>
          <thead>
            <tr>
              <th>Name</th>
              <th>Email</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {rows.map((c) => (
              <tr key={c.sk}>
                <td>{c.name}</td>
                <td>{c.email}</td>
                <td>
                  <button className="danger" type="button" onClick={() => onDelete(c.sk)}>
                    Delete
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="card">
        <h2>New client</h2>
        <form onSubmit={onCreate}>
          <input name="name" placeholder="Client name" required />
          <input name="email" type="email" placeholder="Email (optional)" />
          <button type="submit">Create</button>
        </form>
      </div>
    </>
  );
}
