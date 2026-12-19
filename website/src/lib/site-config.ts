/**
 * Live business settings for the website, read from the PEZVO API's public
 * config (GET /api/config, keys in api/Application/Services/PublicConfigPolicy.cs).
 *
 * Kept free of imports on purpose: tests/site-config.cjs transpiles this file
 * on its own and runs it in a bare VM, like tests/banners.cjs.
 *
 * Rule: a valid live value always wins. The fallback (src/lib/fallback.ts) is
 * used per field only when the API is unreachable, or when a key is missing or
 * clearly invalid (for example a seed placeholder phone number).
 */
export type SiteConfig = {
  /** True when the values came from the live API. */
  live: boolean;
  /** Dialable phone numbers, E.164 (+91XXXXXXXXXX). The first is primary. */
  phones: string[];
  /** WhatsApp number, digits only (91XXXXXXXXXX). */
  whatsapp: string;
  email: string;
  /** 24h "HH:mm" */
  hoursOpen: string;
  hoursClose: string;
  deliveryHours: { standard: number; express: number; specialty: number };
  /** Extra charge for express turnaround, in rupees. 0 when not configured. */
  expressCharge: number;
  /** Optional site-wide notice set in admin (announcement_text). */
  announcement: string;
  /** Logo uploaded in admin (brand_logo_url): an API path or https URL. "" = built-in logo. */
  logoUrl: string;
};

export type RawConfig = Record<string, string> | null | undefined;

const PLACEHOLDER_PHONES = new Set(["9876543210", "1234567890", "0000000000", "9999999999"]);

/** "+91 98765 43210", "09876543210", "919876543210" → "9876543210"; anything else → null. */
export function indianMobile(value: string | null | undefined): string | null {
  let digits = (value || "").replace(/\D/g, "");
  if (digits.length === 12 && digits.startsWith("91")) digits = digits.slice(2);
  else if (digits.length === 11 && digits.startsWith("0")) digits = digits.slice(1);
  if (!/^[6-9]\d{9}$/.test(digits) || PLACEHOLDER_PHONES.has(digits)) return null;
  return digits;
}

/** "+918828676480" → "+91 88286 76480" */
export function displayPhone(e164: string): string {
  const d = indianMobile(e164);
  return d ? `+91 ${d.slice(0, 5)} ${d.slice(5)}` : e164;
}

/** Only the brand's own addresses are published: @pezvo.in, or the official Pezvo Gmail. */
export function brandEmail(value: string | null | undefined): string | null {
  const email = (value || "").trim().toLowerCase();
  return /^[^\s@]+@pezvo\.in$/.test(email) || email === "pezvo.official@gmail.com" ? email : null;
}

function hhmm(value: string | null | undefined): string | null {
  const m = /^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec((value || "").trim());
  if (!m) return null;
  const h = Number(m[1]), min = Number(m[2]);
  return h < 24 && min < 60 ? `${String(h).padStart(2, "0")}:${m[2]}` : null;
}

function positive(value: string | null | undefined, max = 24 * 30): number | null {
  const n = Number((value || "").trim());
  return Number.isFinite(n) && n > 0 && n <= max ? n : null;
}

/** "08:00" → "8am", "21:30" → "9:30pm" */
export function clock(value: string): string {
  const [h, m] = value.split(":").map(Number);
  const suffix = h >= 12 ? "pm" : "am";
  const hour = h % 12 === 0 ? 12 : h % 12;
  return `${hour}${m ? `:${String(m).padStart(2, "0")}` : ""}${suffix}`;
}

export function hoursDisplay(c: Pick<SiteConfig, "hoursOpen" | "hoursClose">): string {
  return `${clock(c.hoursOpen)}–${clock(c.hoursClose)}, every day`;
}

/** Only the API's own logo path or an https link; anything else = built-in logo. */
export function logoUrl(value: string | null | undefined): string {
  const v = (value || "").trim();
  return v.startsWith("/api/brand/logo") || v.startsWith("https://") ? v : "";
}

export function parseSiteConfig(raw: RawConfig, fallback: SiteConfig): SiteConfig {
  if (!raw || typeof raw !== "object") return { ...fallback, live: false };
  const phone = indianMobile(raw.contact_phone);
  const standard = positive(raw.delivery_hours_standard);
  const express = positive(raw.delivery_hours_express);
  const specialty = positive(raw.delivery_hours_specialty);
  const charge = Number((raw.express_charge || "").trim());
  return {
    live: true,
    phones: phone ? [`+91${phone}`] : fallback.phones,
    whatsapp: phone ? `91${phone}` : fallback.whatsapp,
    email: brandEmail(raw.contact_email) ?? fallback.email,
    hoursOpen: hhmm(raw.operating_start) ?? fallback.hoursOpen,
    hoursClose: hhmm(raw.operating_end) ?? fallback.hoursClose,
    deliveryHours: {
      standard: standard ?? fallback.deliveryHours.standard,
      express: express ?? fallback.deliveryHours.express,
      specialty: specialty ?? fallback.deliveryHours.specialty,
    },
    expressCharge: raw.express_charge !== undefined && Number.isFinite(charge) && charge >= 0 ? charge : fallback.expressCharge,
    announcement: typeof raw.announcement_text === "string" ? raw.announcement_text.trim().slice(0, 240) : "",
    logoUrl: logoUrl(raw.brand_logo_url),
  };
}

export function whatsappHref(c: Pick<SiteConfig, "whatsapp">, message: string): string {
  return `https://wa.me/${c.whatsapp}?text=${encodeURIComponent(message)}`;
}

/** Delivery-time answer shared by the FAQ pages, templated from live turnaround hours. */
export function turnaroundAnswer(c: Pick<SiteConfig, "deliveryHours" | "expressCharge">): string {
  const { standard, express, specialty } = c.deliveryHours;
  const charge = c.expressCharge > 0 ? ` for an extra ₹${c.expressCharge}` : "";
  return `Standard care is usually back within ${standard} hours, and express care within ${express} hours${charge}. Specialty items such as leather, carpets and heavy occasion wear can take up to ${specialty} hours. Our team confirms the expected delivery window when arranging your pickup, so mention any deadline.`;
}
