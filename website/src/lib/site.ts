/**
 * Static PEZVO brand facts that the API does not own.
 *
 * Contact numbers, email, opening hours, turnaround hours, prices, zones and
 * offers come from the PEZVO API (src/lib/api.ts → getSiteConfig/getServices/
 * getZones/getFestival). Their unreachable-API fallback lives only in
 * src/lib/fallback.ts. Do not add API-owned values here.
 */
export const site = {
  name: "PEZVO", legalName: "PEZVO", promise: "Freshness, Delivered.",
  tagline: "Premium Laundry & Dry Cleaning",
  description: "Thoughtful laundry, specialist dry cleaning and precision finishing for the clothes you love. Discover PEZVO garment care and doorstep pickup in Navi Mumbai.",
  url: process.env.NEXT_PUBLIC_SITE_URL || "http://localhost:3100",
  // No public address key exists in the API's public config yet.
  address: { line1: "Shop No. 02", line2: "Kukshet Gaon, Plot No. 232, Sector 14", locality: "Nerul (W)", city: "Navi Mumbai", pincode: "400706", get full() { return `${this.line1}, ${this.line2}, ${this.locality}, ${this.city} ${this.pincode}`; } },
  city: "Navi Mumbai", state: "Maharashtra", country: "IN",
  social: { instagram: process.env.NEXT_PUBLIC_INSTAGRAM_URL || "", facebook: process.env.NEXT_PUBLIC_FACEBOOK_URL || "", linkedin: process.env.NEXT_PUBLIC_LINKEDIN_URL || "" },
  playStore: process.env.NEXT_PUBLIC_PLAY_STORE_URL || "/book-pickup", appStore: process.env.NEXT_PUBLIC_APP_STORE_URL || "/book-pickup",
} as const;
export const NAV_LINKS = [{ href: "/services", label: "Our services" }, { href: "/how-it-works", label: "How it works" }, { href: "/pricing", label: "Pricing" }, { href: "/about", label: "Our story" }, { href: "/contact", label: "Contact" }] as const;
