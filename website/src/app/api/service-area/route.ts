import { NextResponse } from "next/server";

/**
 * Pincode check relay: GET /api/service-area?pincode=400706 →
 * {API}/api/service-zones/check/{pincode}. Server-side, so no CORS is needed.
 * (Named service-area rather than coverage: the repo ignores any coverage/ dir.)
 */
const API = (process.env.NEXT_PUBLIC_PEZVO_API_BASE_URL || "").replace(/\/$/, "");
const UNAVAILABLE = { serviceable: false, name: null, message: "Live availability is unavailable. Please call our team to confirm your area." };

export async function GET(req: Request) {
  const pincode = new URL(req.url).searchParams.get("pincode")?.trim() || "";
  if (!/^\d{6}$/.test(pincode)) return NextResponse.json({ serviceable: false, name: null, message: "Enter a valid 6-digit pincode." }, { status: 400 });
  if (!API) return NextResponse.json(UNAVAILABLE, { status: 503 });
  try {
    const response = await fetch(`${API}/api/service-zones/check/${pincode}`, {
      headers: { Accept: "application/json" },
      signal: AbortSignal.timeout(15000),
      next: { revalidate: 300 },
    } as RequestInit);
    const body = (await response.json()) as { data?: Record<string, unknown> | null };
    const d = body?.data;
    const serviceable = typeof d?.isServiceable === "boolean" ? d.isServiceable : d?.serviceable;
    if (typeof serviceable !== "boolean") return NextResponse.json(UNAVAILABLE, { status: 503 });
    const name = typeof d?.zoneName === "string" ? d.zoneName : typeof d?.name === "string" ? d.name : null;
    const message = typeof d?.message === "string" && d.message ? d.message : serviceable ? "We collect in your area." : "We don’t collect in this area yet.";
    return NextResponse.json({ serviceable, name, message });
  } catch {
    return NextResponse.json(UNAVAILABLE, { status: 503 });
  }
}
