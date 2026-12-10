import { NextResponse } from "next/server";
import { buildLeadRequest } from "@/lib/lead";

/**
 * Server-side relay for every website enquiry form into PEZVO's own lead API
 * (POST {NEXT_PUBLIC_PEZVO_API_BASE_URL}/api/leads → admin "Website enquiries").
 * Running server-side keeps the browser off the API origin (no CORS needed).
 * Success is reported only when the API confirms it saved the lead.
 */
const API = (process.env.NEXT_PUBLIC_PEZVO_API_BASE_URL || "").replace(/\/$/, "");
const UNAVAILABLE = "We couldn’t send your request. Please call or WhatsApp our team.";

function fail(message: string, status: number) {
  return NextResponse.json({ ok: false, message }, { status });
}

export async function POST(req: Request) {
  const origin = req.headers?.get?.("origin");
  if (origin) {
    try {
      if (new URL(origin).host !== new URL(req.url).host) return fail("Please submit from this website.", 403);
    } catch {
      return fail("Please submit from this website.", 403);
    }
  }
  let raw: unknown;
  try { raw = await req.json(); } catch { return fail("Malformed request.", 400); }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return fail("Malformed request.", 400);
  const body = raw as Record<string, unknown>;
  // Honeypot: answer like a success so a bot learns nothing; nothing is forwarded.
  if (typeof body.hp === "string" && body.hp.trim()) return NextResponse.json({ ok: true });

  const built = buildLeadRequest(body);
  if (!built.ok) return fail(built.message, 400);
  if (!API) return fail("Online enquiries are not available yet. Please call or WhatsApp our team.", 503);

  try {
    const response = await fetch(`${API}/api/leads`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(built.request),
      signal: AbortSignal.timeout(20000),
      cache: "no-store",
    });
    let result: { success?: boolean; message?: string | null; errors?: string[] | null } | null = null;
    try { result = await response.json(); } catch { /* non-JSON upstream error */ }
    if (response.ok && result?.success === true) return NextResponse.json({ ok: true });
    if (response.status === 429) return fail("Too many requests from this connection. Please try again in a minute, or call our team.", 429);
    if (response.status === 400) {
      const detail = Array.isArray(result?.errors) && result!.errors!.length ? result!.errors!.join(" ") : result?.message;
      return fail(detail || "Please check your details and try again.", 400);
    }
  } catch { /* Timed out or unreachable: report it, never fabricate success. */ }
  return fail(UNAVAILABLE, 502);
}
