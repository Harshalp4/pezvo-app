import { isFestivalOn, promoBadge, type Festival } from "@/lib/festival";
import type { Banner } from "@/lib/banners";

/**
 * Site-wide offer/notice line, entirely from the API (admin-managed):
 *   1. live festival (GET /api/festival): ribbon text + live promo code
 *   2. first live website banner (GET /api/banners?surface=web): title/subtitle
 *   3. announcement_text from GET /api/config
 * Renders nothing when the API has nothing live, or is unreachable — offers
 * are never invented or kept from a stale copy.
 */
export default function OfferStrip({ festival, banners, announcement }: { festival: Festival | null; banners: Banner[]; announcement: string }) {
  let text = "";
  let code = "";
  if (festival && isFestivalOn(festival, new Date().toISOString())) {
    text = festival.ribbonText || festival.headline || festival.name;
    if (festival.promo) {
      text = `${text}${text ? " · " : ""}${promoBadge(festival.promo)}${festival.promo.minOrderAmount > 0 ? ` on orders above ₹${festival.promo.minOrderAmount}` : ""}`;
      code = festival.promo.code;
    }
  } else if (banners[0]) {
    text = [banners[0].title, banners[0].subtitle].filter(Boolean).join(" · ");
  } else if (announcement) {
    text = announcement;
  }
  if (!text) return null;
  return <div className="pz-offer-strip" role="note" style={{ background: "#073d4b", color: "#fff", textAlign: "center", fontSize: 12, letterSpacing: ".04em", padding: "9px 16px", lineHeight: 1.5 }}>
    {text}{code && <> · Use code <b style={{ fontWeight: 600, letterSpacing: ".08em" }}>{code}</b></>}
  </div>;
}
