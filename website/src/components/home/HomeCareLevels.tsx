"use client";

import Link from "next/link";
import { useState } from "react";
import { ArrowUpRight, MapPin, PhoneCall, Smartphone } from "lucide-react";
import CareLevelPicker from "@/components/pezvo/CareLevelPicker";
import PincodeCheck from "@/components/home/PincodeCheck";
import { useCallbackModal } from "@/components/CallbackProvider";
import { careLevelsOf, careRateRows, initialCareLevel, levelFromPrice, serviceTitle } from "@/lib/care-levels";
import { pricingUnit } from "@/lib/pricing-visuals";
import { site } from "@/lib/site";
import type { Service } from "@/lib/types";

const rupees = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 2 });
const ROWS = 9;

/**
 * The home page's first section, as in the agreed wireframe: pick a care level
 * (names, ticks, prices, turnaround and badge all from GET /api/services), a
 * price list that switches with it, then pincode check, callback and the app.
 */
export default function HomeCareLevels({ service, live, zones }: { service: Service; live: boolean; zones: string[] }) {
  const levels = careLevelsOf(service);
  const [level, setLevel] = useState(() => initialCareLevel(service));
  const { open } = useCallbackModal();
  const title = serviceTitle(service);
  const current = levels.find(l => l.code === level) ?? levels[0];
  const rows = careRateRows(service, current?.code);
  const shown = rows.slice(0, ROWS);
  // Cards say "for a shirt" only when the card price really is the shirt price at every level.
  const shirt = (code: string) => careRateRows(service, code).find(r => /^shirt$/i.test(r.name))?.price;
  const cardsAreShirt = levels.length > 0 && levels.every(l => shirt(l.code) === levelFromPrice(service, l.code));
  const pricing = `/pricing?service=${encodeURIComponent(service.name)}${current ? `&care=${encodeURIComponent(current.code)}` : ""}`;
  const storeLinks = [
    site.playStore.startsWith("https://") ? { href: site.playStore, label: "Google Play" } : null,
    site.appStore.startsWith("https://") ? { href: site.appStore, label: "App Store" } : null,
  ].filter((l): l is { href: string; label: string } => !!l);

  return <section className="pz-section pz-home-care" id="care-levels" aria-labelledby="home-care-title">
    <div className="pz-container">
      <div className="pz-section-heading">
        <div><p className="pz-eyebrow">{title.toUpperCase()}</p><h2 id="home-care-title">Pick your care level.<br /><em>Know the price before we collect.</em></h2></div>
        <div><p>{cardsAreShirt ? "Card prices are for a shirt." : "Card prices are the lowest per piece."} The final bill is made after the count, and you approve it.</p><Link className="pz-text-link" href={pricing}>See the complete rate card <ArrowUpRight size={17} /></Link></div>
      </div>

      <CareLevelPicker service={service} levels={levels} value={current?.code ?? null} onChange={setLevel} label={`Choose your ${title} care level`} />

      {current && <div className="pz-home-rates">
        <p className="pz-home-rates-title" aria-live="polite"><b>{current.name}</b> prices per piece</p>
        <ul>{shown.map(r => <li key={r.name}><span>{r.name}</span><i aria-hidden="true" /><b>₹{rupees.format(r.price)}<small> / {pricingUnit(r.name)}</small></b></li>)}</ul>
        <p className="pz-note">{rows.length > ROWS && <><Link href={pricing}>+{rows.length - ROWS} more pieces on the rate card</Link> · </>}{cardsAreShirt && `₹${rupees.format(levelFromPrice(service, current.code))} for a shirt · `}Final bill after the count.{!live && " Indicative prices from our last published rate card; our team confirms the current price."}</p>
      </div>}

      <div className="pz-home-next">
        <div className="pz-home-next-pin">
          <h3><MapPin size={17} aria-hidden="true" /> Do we collect near you?</h3>
          <PincodeCheck variant="panel" source="home-care-pincode" />
          {zones.length > 0 && <p className="pz-note">We collect in {zones.slice(0, 6).join(", ")}{zones.length > 6 ? " and nearby" : ""}. Pickup is confirmed by our team.</p>}
        </div>
        <div>
          <h3><PhoneCall size={17} aria-hidden="true" /> Rather talk to us?</h3>
          <p>Leave your number and our team calls you back to book the pickup.</p>
          <button type="button" className="pz-button" onClick={() => open({ source: "home-care-callback", service: service.name, careLevel: current?.code })}>Get a callback <ArrowUpRight size={17} /></button>
        </div>
        <div>
          <h3><Smartphone size={17} aria-hidden="true" /> Book in the app</h3>
          <p>Pick items and care level, choose a slot and track your order.</p>
          <a className="pz-button pz-button-quiet" href={site.appUrl} target="_blank" rel="noopener noreferrer">Open the app <ArrowUpRight size={17} /></a>
          {storeLinks.length > 0 && <p className="pz-home-stores">{storeLinks.map(l => <a key={l.label} href={l.href} target="_blank" rel="noopener noreferrer">{l.label}</a>)}</p>}
        </div>
      </div>
    </div>
  </section>;
}
