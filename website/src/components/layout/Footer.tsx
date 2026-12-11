import Link from "next/link";
import BrandLogo from "@/components/pezvo/BrandLogo";
import { ArrowUpRight } from "lucide-react";
import { site } from "@/lib/site";
import { displayPhone, hoursDisplay, whatsappHref, type SiteConfig } from "@/lib/site-config";
export default function Footer({ config }: { config: SiteConfig }) { return <footer className="pz-footer"><div className="pz-container pz-footer-grid">
  <div className="pz-footer-brand"><Link href="/" aria-label="PEZVO home"><BrandLogo footer /></Link><p>A little more care for your clothes.<br/>A little more time for you.</p><span>PREMIUM LAUNDRY & DRY CLEANING</span></div>
  <div><h2>Explore</h2>{[["Services","/services"],["Pricing","/pricing"],["How it works","/how-it-works"],["The care journal","/blog"]].map(([t,h])=><Link key={h} href={h}>{t}</Link>)}</div>
  <div><h2>PEZVO</h2>{[["Our story","/about"],["The care gallery","/gallery"],["For business","/business"],["Questions & answers","/faq"]].map(([t,h])=><Link key={h} href={h}>{t}</Link>)}</div>
  <div><h2>Let’s talk</h2><a href={`tel:${config.phones[0]}`}>{displayPhone(config.phones[0])}</a><a href={whatsappHref(config, "Hi PEZVO, I’d like to enquire about garment care.")} target="_blank" rel="noopener noreferrer">Chat on WhatsApp <ArrowUpRight size={14}/></a><Link href="/contact#coverage">Serving Kalyan &amp; Dombivli</Link>{config.email && <a href={`mailto:${config.email}`}>{config.email}</a>}<p className="pz-footer-hours">{hoursDisplay(config)}</p>{Object.entries(site.social).filter(([,url])=>url).map(([name,url])=><a key={name} href={url} target="_blank" rel="noopener noreferrer">{name}</a>)}</div>
  </div><div className="pz-container pz-footer-bottom"><p>© {new Date().getFullYear()} PEZVO. All rights reserved.</p><div><Link href="/privacy">Privacy policy</Link><Link href="/terms">Terms of service</Link></div><span>Freshness, Delivered.</span></div></footer>; }
