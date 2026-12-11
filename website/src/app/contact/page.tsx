import type { Metadata } from "next";
import PageHeader from "@/components/ui/PageHeader";
import Action from "@/components/pezvo/Action";
import BusinessEnquiryForm from "@/components/pezvo/BusinessEnquiryForm";
import BrandDrop from "@/components/pezvo/BrandDrop";
import PincodeCheck from "@/components/home/PincodeCheck";
import { site } from "@/lib/site";
import { getSiteConfig, getZones } from "@/lib/api";
import { displayPhone, hoursDisplay, whatsappHref } from "@/lib/site-config";

export const revalidate = 300;
export const metadata: Metadata = {
  title: "Contact & service areas",
  description: "Talk to PEZVO about bulk laundry, commercial garment and linen care, or a personal pickup in Kalyan and Dombivli.",
  alternates: { canonical: "/contact" },
};

export default async function Contact() {
  const [{ zones, live }, config] = await Promise.all([getZones(), getSiteConfig()]);
  return <>
    <PageHeader kicker="LET’S TALK" lead="Good care starts" accent="with a conversation." sub={`A question about a delicate fabric? Ready for your first pickup? We’re here to help, ${hoursDisplay(config)}.`} />
    <section className="pz-section">
      <div className="pz-container pz-content-grid">
        <div>
          <div className="pz-contact-block"><h2>CALL OUR TEAM</h2>{config.phones.map(p => <a key={p} href={`tel:${p}`}>{displayPhone(p)}</a>)}</div>
          <div className="pz-contact-block"><h2>CHAT WITH US</h2><a href={whatsappHref(config, "Hi PEZVO, I’d like to enquire about a pickup.")} target="_blank" rel="noopener noreferrer">Start a WhatsApp conversation ↗</a>{config.email && <a href={`mailto:${config.email}`}>{config.email}</a>}</div>
          <div className="pz-contact-block"><h2>VISIT THE TEAM</h2><address>{site.address.line1}<br />{site.address.line2}<br />{site.address.locality}, {site.city} {site.address.pincode}</address><a className="pz-text-link" href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(site.address.full)}`} target="_blank" rel="noopener noreferrer">Find us on Maps ↗</a></div>
        </div>
        <div className="pz-contact-panel">
          <span className="pz-gold"><BrandDrop /></span>
          <h2>One less thing<br /><em>on your list.</em></h2>
          <p>Leave your number and tell us what needs care. We’ll confirm your service, price and pickup details with you.</p>
          <Action source="contact">Request a callback</Action>
          <p className="pz-note">A request is not a confirmed booking. Our team confirms availability before collection.</p>
        </div>
      </div>
    </section>
    <div className="pz-section pz-contact-enquiry-section">
      <div className="pz-container"><BusinessEnquiryForm /></div>
    </div>
    <section className="pz-section pz-coverage" id="coverage"><div className="pz-container pz-coverage-grid"><div><p className="pz-eyebrow">YOUR NEIGHBOURHOOD. YOUR PEZVO.</p><h2>A fresh start,<br /><em>closer to home.</em></h2><div className="pz-zone-list">{zones.map(z => <span key={z.id}>{z.name} · {z.pincode}</span>)}</div>{!live && <p className="pz-note">Areas shown from the existing service catalogue. Please confirm current pickup availability.</p>}</div><div className="pz-coverage-form"><h3>Do we collect near you?</h3><p>Enter your 6-digit pincode.</p><PincodeCheck variant="panel" source="contact-coverage" /></div></div></section>
  </>;
}
