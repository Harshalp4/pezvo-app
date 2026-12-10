"use client";
import { useState } from "react";
import { readCampaign } from "@/lib/attribution";
import { mergeCampaign, normalizePhone } from "@/lib/lead";
import { displayPhone } from "@/lib/site-config";
import { useSiteData } from "@/components/SiteConfigProvider";
import { trackWebsiteEvent } from "@/components/WebsiteAnalytics";

const MESSAGE_MAX = 700; // leaves room for email/article inside the API's 1,000-character note
const CONSENT = "I agree to be contacted about this enquiry.";

/**
 * Article/campaign enquiry form. Submits to /api/lead, which relays to PEZVO's
 * POST /api/leads (admin → Website enquiries). Success shows only after the
 * API confirms the lead was saved.
 */
export default function EnquiryForm({ services }: { services: string[] }) {
  const { config } = useSiteData();
  const [sent, setSent] = useState(false), [busy, setBusy] = useState(false), [error, setError] = useState("");
  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const form = new FormData(event.currentTarget);
    const get = (k: string) => String(form.get(k) ?? "").trim();
    if (!get("name")) { setError("Please enter your name."); return; }
    const phone = normalizePhone(get("phone"));
    if (!/^\d{10}$/.test(phone)) { setError("Enter a valid 10-digit mobile number."); return; }
    const email = get("email");
    if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { setError("Enter a valid email address, or leave it blank."); return; }
    if (!get("message")) { setError("Tell us briefly how we can help."); return; }
    if (form.get("consent") !== "on") { setError("Please tick the box so our team can contact you."); return; }
    const query = new URLSearchParams(window.location.search);
    const article = (query.get("article") || "").trim();
    const notes = [
      get("message"),
      ...(email ? [`Email: ${email}`] : []),
      ...(/^[a-z0-9][a-z0-9-]{0,100}$/.test(article) ? [`Article: ${article}`] : []),
      `Consent: ${CONSENT}`,
    ].join("\n");
    setBusy(true); setError("");
    try {
      const response = await fetch("/api/lead", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: get("name"), phone, pincode: get("pincode") || undefined, service: get("service") || undefined,
          notes, source: "website-enquire", utm: mergeCampaign(readCampaign(), query.get("campaign"), article) || undefined,
          hp: get("companyWebsite"),
        }),
      });
      const result = await response.json().catch(() => ({}));
      if (!response.ok || result.ok !== true) throw new Error(result.message || "We couldn’t send your enquiry.");
      setSent(true);
      trackWebsiteEvent("generate_lead", { service: get("service") || "enquiry" });
    } catch (e) {
      setError(e instanceof Error ? e.message : "We couldn’t send your enquiry.");
    } finally { setBusy(false); }
  }
  if (sent) return <p role="status">Thank you. Your enquiry has reached the PEZVO team, and we’ll call you shortly.</p>;
  const input = { display: "block", width: "100%", padding: "12px", border: "1px solid #c8cbd8", borderRadius: "8px", marginTop: "6px", color: "#073d4b", background: "#fff" } as const;
  return <form onSubmit={submit} noValidate style={{ display: "grid", gap: "20px", maxWidth: 600 }}>
    <label>Your name<input name="name" required maxLength={100} autoComplete="name" style={input} /></label>
    <label>Mobile number<input name="phone" required type="tel" inputMode="tel" maxLength={16} autoComplete="tel" placeholder="10-digit mobile number" style={input} /></label>
    <label>Email address <small>(optional)</small><input name="email" type="email" maxLength={254} autoComplete="email" style={input} /></label>
    <label>Pincode <small>(optional)</small><input name="pincode" inputMode="numeric" pattern="[0-9]{6}" maxLength={6} autoComplete="postal-code" style={input} /></label>
    <label>What do you need help with?<select name="service" defaultValue="" style={input}><option value="">Not sure / general question</option>{services.map(s => <option key={s}>{s}</option>)}<option>Bulk or business care</option></select></label>
    <label>How can we help?<textarea name="message" required maxLength={MESSAGE_MAX} rows={4} style={input} /></label>
    <div aria-hidden="true" style={{ position: "absolute", left: -10000 }}><label>Company website<input name="companyWebsite" tabIndex={-1} autoComplete="off" /></label></div>
    <label style={{ display: "flex", gap: 10, alignItems: "start" }}><input type="checkbox" name="consent" required />{CONSENT}</label>
    <p style={{ fontSize: 13 }}>Your details are used to handle your enquiry. <a href="/privacy">Privacy policy</a></p>
    {error && <p role="alert">{error} You can also call <a href={`tel:${config.phones[0]}`}>{displayPhone(config.phones[0])}</a>.</p>}
    <button disabled={busy} type="submit" style={{ background: "#073d4b", color: "#fff", padding: 14, borderRadius: 8, border: 0 }}>{busy ? "Sending…" : "Send enquiry"}</button>
  </form>;
}
