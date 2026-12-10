/**
 * The PEZVO lead contract: POST {API}/api/leads with CreateLeadRequest
 * (api/Application/DTOs/Lead/LeadDtos.cs, rules in
 * api/Application/Validators/CreateLeadRequestValidator.cs). Leads appear in
 * PEZVO admin → Website enquiries.
 *
 * Every website form (callback modal, /enquire, business enquiry) builds its
 * request here so the limits match the API exactly. Kept free of imports:
 * tests/lead-delivery.cjs transpiles it on its own.
 */
export type LeadRequest = {
  name: string;
  phone: string;
  pincode: string | null;
  area: string | null;
  service: string | null;
  preferredSlot: string | null;
  notes: string | null;
  source: string;
  utm: string | null;
  hp: string;
};

/** API validator limits. */
export const LEAD_LIMITS = { name: 100, area: 120, service: 80, preferredSlot: 40, notes: 1000, source: 80, utm: 500 } as const;

const UTM_KEYS = ["utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content"] as const;

/** Campaign label rule shared with api/Application/Services/CampaignLabels.cs. */
export function isCampaignLabel(value: string): boolean {
  return value.length > 0 && value.length <= 120 && /^[a-zA-Z0-9_ .-]+$/.test(value) && !/\d{8,}/.test(value);
}

/** Keeps only the five utm_* labels, in API order; returns "" when none survive. */
export function sanitizeUtm(raw: string | null | undefined): string {
  const input = new URLSearchParams((raw || "").replace(/^\?/, ""));
  const out = new URLSearchParams();
  for (const key of UTM_KEYS) {
    const value = input.get(key)?.trim();
    if (value && isCampaignLabel(value)) out.set(key, value);
  }
  const s = out.toString();
  return s.length <= LEAD_LIMITS.utm ? s : "";
}

/**
 * Article/content campaigns link to /enquire?campaign=…&article=…. The API only
 * stores utm_* labels, so these map to utm_campaign / utm_content when the
 * visitor has no explicit utm_* value for them.
 */
export function mergeCampaign(utm: string, campaign?: string | null, article?: string | null): string {
  const params = new URLSearchParams(sanitizeUtm(utm));
  const c = (campaign || "").trim(), a = (article || "").trim();
  if (c && isCampaignLabel(c) && !params.has("utm_campaign")) params.set("utm_campaign", c);
  if (a && isCampaignLabel(a) && !params.has("utm_content")) params.set("utm_content", a);
  return sanitizeUtm(params.toString());
}

/** "+91 98765 43210" / "09876543210" → "9876543210". The API requires exactly 10 digits. */
export function normalizePhone(value: string): string {
  const digits = (value || "").replace(/\D/g, "");
  if (digits.length === 12 && digits.startsWith("91")) return digits.slice(2);
  if (digits.length === 11 && digits.startsWith("0")) return digits.slice(1);
  return digits;
}

export type LeadInput = Partial<Record<keyof LeadRequest, unknown>>;
export type LeadResult = { ok: true; request: LeadRequest } | { ok: false; message: string };

function text(value: unknown): string | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== "string") throw new TypeError("not a string");
  const t = value.trim();
  return t ? t : null;
}

/** Validates against the API's rules and returns the exact CreateLeadRequest body. */
export function buildLeadRequest(input: LeadInput): LeadResult {
  let name, phone, pincode, area, service, preferredSlot, notes, source, utm, hp;
  try {
    name = text(input.name); phone = text(input.phone); pincode = text(input.pincode); area = text(input.area);
    service = text(input.service); preferredSlot = text(input.preferredSlot); notes = text(input.notes);
    source = text(input.source); utm = text(input.utm); hp = text(input.hp);
  } catch {
    return { ok: false, message: "Invalid form values." };
  }
  if (!name || name.length > LEAD_LIMITS.name) return { ok: false, message: `Please enter your name (up to ${LEAD_LIMITS.name} characters).` };
  const digits = normalizePhone(phone || "");
  if (!/^\d{10}$/.test(digits)) return { ok: false, message: "Enter a valid 10-digit mobile number." };
  if (pincode && !/^\d{6}$/.test(pincode)) return { ok: false, message: "Enter a valid 6-digit pincode." };
  if ((area?.length || 0) > LEAD_LIMITS.area) return { ok: false, message: `Please keep the area under ${LEAD_LIMITS.area} characters.` };
  if ((service?.length || 0) > LEAD_LIMITS.service) return { ok: false, message: "Please choose a shorter service name." };
  if ((preferredSlot?.length || 0) > LEAD_LIMITS.preferredSlot) return { ok: false, message: "Please choose a preferred time." };
  if ((notes?.length || 0) > LEAD_LIMITS.notes) return { ok: false, message: `Please keep your message under ${LEAD_LIMITS.notes.toLocaleString("en-IN")} characters.` };
  const cleanSource = (source || "website").replace(/[^a-z0-9_-]/gi, "-").slice(0, LEAD_LIMITS.source);
  return {
    ok: true,
    request: {
      name, phone: digits, pincode, area, service, preferredSlot, notes,
      source: cleanSource || "website",
      utm: sanitizeUtm(utm) || null,
      hp: hp || "",
    },
  };
}
