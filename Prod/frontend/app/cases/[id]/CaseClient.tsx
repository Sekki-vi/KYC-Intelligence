"use client";

import { Fragment, useEffect, useState } from "react";
import { api } from "@/lib/api";

type Doc = {
  id: string;
  name: string;
  status: string;
  extraction?: { doc_type?: string; fields?: unknown };
};
type Case = {
  sk: string;
  name: string;
  client_name: string;
  status: string;
  documents: Doc[];
  report?: {
    summary?: string;
    findings?: { severity: string; message: string }[];
    specialists?: Record<string, string>;
    missing_documents?: string[];
  };
};

export default function CaseClient({ id }: { id: string }) {
  const [c, setC] = useState<Case | null>(null);
  const [err, setErr] = useState("");

  async function load() {
    setC(await api<Case>("GET", `/cases/${id}`));
  }

  useEffect(() => {
    load().catch((e) => setErr(e.message));
  }, [id]);

  useEffect(() => {
    if (c?.status !== "processing") return;
    const t = setTimeout(() => load().catch(() => undefined), 5000);
    return () => clearTimeout(t);
  }, [c?.status, id]);

  if (!c) return <p>{err || "Loading…"}</p>;
  const r = c.report;

  return (
    <>
      <div className="card">
        <h1>{c.name}</h1>
        <p>
          {c.client_name} <span className="badge">{c.status.replaceAll("_", " ")}</span>
        </p>
        <button
          className="secondary"
          type="button"
          onClick={async () => {
            if (!confirm("Delete this case?")) return;
            await api("DELETE", `/cases/${id}`);
            window.location.href = "/";
          }}
        >
          Delete case
        </button>
      </div>
      <div className="card">
        <h2>Documents</h2>
        <table>
          <tbody>
            {c.documents.map((d) => (
              <Fragment key={d.id}>
                <tr>
                  <td>{d.name}</td>
                  <td>
                    <span className="badge">{d.status}</span>
                  </td>
                  <td>{d.extraction?.doc_type}</td>
                  <td>
                    <a
                      href="#"
                      onClick={async (e) => {
                        e.preventDefault();
                        const res = await api<{ url: string }>("GET", `/cases/${id}/documents/${d.id}`);
                        window.open(res.url);
                      }}
                    >
                      View
                    </a>{" "}
                    <a
                      href="#"
                      onClick={async (e) => {
                        e.preventDefault();
                        await api("DELETE", `/cases/${id}/documents/${d.id}`);
                        await load();
                      }}
                    >
                      Remove
                    </a>
                  </td>
                </tr>
                {d.extraction ? (
                  <tr>
                    <td colSpan={4}>
                      <pre>{JSON.stringify(d.extraction.fields ?? d.extraction, null, 2)}</pre>
                    </td>
                  </tr>
                ) : null}
              </Fragment>
            ))}
          </tbody>
        </table>
        <p>
          <input
            type="file"
            multiple
            accept=".pdf,.png,.jpg,.jpeg,.txt,.docx"
            onChange={async (e) => {
              try {
                for (const file of Array.from(e.target.files || [])) {
                  if (file.size > 3 * 1024 * 1024) throw new Error(`${file.name} exceeds 3 MB`);
                  const data = await new Promise<string>((res, rej) => {
                    const fr = new FileReader();
                    fr.onload = () => res(String(fr.result).split(",")[1]);
                    fr.onerror = () => rej(fr.error);
                    fr.readAsDataURL(file);
                  });
                  await api("POST", `/cases/${id}/documents`, {
                    name: file.name,
                    content_type: file.type || "application/octet-stream",
                    data,
                  });
                }
                await load();
              } catch (ex) {
                setErr((ex as Error).message);
              }
            }}
          />
          <button
            type="button"
            onClick={async () => {
              try {
                await api("POST", `/cases/${id}/analyze`);
                await load();
              } catch (ex) {
                setErr((ex as Error).message);
              }
            }}
          >
            Analyze documents
          </button>
          {err ? <span className="error"> {err}</span> : null}
        </p>
      </div>
      {r ? (
        <div className="card">
          <h2>Review</h2>
          <p>{r.summary}</p>
          <table>
            <tbody>
              {(r.findings || []).map((f, i) => (
                <tr key={i}>
                  <td>
                    <span className="badge">{f.severity}</span>
                  </td>
                  <td>{f.message}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {r.specialists ? (
            <table>
              <tbody>
                {Object.entries(r.specialists).map(([n, s]) => (
                  <tr key={n}>
                    <td>
                      <b>{n}</b>
                    </td>
                    <td>{s}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : null}
          {r.missing_documents?.length ? (
            <p>
              <b>Missing:</b> {r.missing_documents.join(", ")}
            </p>
          ) : null}
        </div>
      ) : null}
    </>
  );
}
