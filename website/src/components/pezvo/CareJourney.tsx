"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { ArrowUpRight } from "lucide-react";
import Action from "./Action";
import BrandDrop from "./BrandDrop";
import "./care-journey.css";

const steps = [
  {
    name: "Request a pickup", title: "Make room", accent: "for a little ease.",
    description: "Tell us what needs care and when a pickup would suit you. We’ll get in touch to agree the details, so it fits around your day.",
    detail: "Your pickup is confirmed personally by our team.",
    image: "/media/pezvo-atelier-droplet.webp", position: "43% center",
    alt: "PEZVO brand concept showing neatly arranged white garments in a bright atelier",
    caption: "A fresh perspective on garment care.",
  },
  {
    name: "Doorstep collection", title: "At your door.", accent: "Off your mind.",
    description: "We collect at the agreed time. Point out a stain, a delicate detail or a special deadline. Your instructions come with your clothes.",
    detail: "Collection availability is confirmed for your address.",
    image: "/media/doorstep-care.webp", position: "32% center",
    alt: "A garment collection at a customer's doorway",
    caption: "Thoughtful service, right at your doorstep.",
  },
  {
    name: "Clean & finish", title: "Every detail.", accent: "Considered.",
    description: "From the fabric and care label to collars and cuffs, we take a closer look. Then comes the appropriate cleaning, careful finishing and a final check.",
    detail: "Pricing and any care limitations are discussed before cleaning.",
    image: "/media/blazer-care.webp", position: "48% center",
    alt: "Steam finishing a navy blazer, with its lapels and fabric clearly visible",
    caption: "The care is in the details.",
  },
  {
    name: "Back to you", title: "Your favourites.", accent: "Fresh again.",
    description: "Cleaned, finished and carefully packed, your garments come back to you. Ready for your wardrobe, and whatever the day has in store.",
    detail: "Delivery timing is arranged with you by our team.",
    image: "/media/pezvo-delivery-droplet.webp", position: "54% center",
    alt: "PEZVO branded delivery concept showing freshly folded clothes arriving at a home",
    caption: "Freshness, delivered. A little time, returned.",
  },
];

export default function CareJourney({ expanded = false }: { expanded?: boolean }) {
  const [active, setActive] = useState(0);
  const chapters = useRef<HTMLOListElement>(null);

  useEffect(() => {
    const desktop = window.matchMedia("(min-width: 901px)");
    let observer: IntersectionObserver | undefined;
    const observe = () => {
      observer?.disconnect();
      if (!desktop.matches || !chapters.current) return;
      const items = Array.from(chapters.current.children);
      // A narrow reading band keeps the photograph aligned with the chapter in view.
      observer = new IntersectionObserver(() => {
        const readingLine = window.innerHeight * .43;
        const nearest = items.reduce((best, item, index) => {
          const bounds = item.getBoundingClientRect();
          const distance = Math.abs(bounds.top + bounds.height / 2 - readingLine);
          return distance < best.distance ? { index, distance } : best;
        }, { index: 0, distance: Infinity });
        setActive(nearest.index);
      }, { rootMargin: "-32% 0px -45% 0px", threshold: 0 });
      items.forEach(item => observer?.observe(item));
    };
    observe();
    desktop.addEventListener("change", observe);
    return () => { observer?.disconnect(); desktop.removeEventListener("change", observe); };
  }, []);

  return <section className="pz-journey" id="how-it-works" aria-labelledby="journey-title">
    <div className="pz-container">
      <div className="pz-journey-heading">
        <div><p className="pz-eyebrow"><BrandDrop /> HOW PEZVO WORKS</p><h2 id="journey-title">From your doorstep.<br /><em>Back to your wardrobe.</em></h2></div>
        <p className="pz-journey-intro">Four simple steps. Thoughtful care all the way.<br />A little more time for everything else.</p>
      </div>

      <div className="pz-journey-story">
        <div className="pz-journey-gallery" aria-hidden="true">
          <div className="pz-journey-photo-stack">
            {steps.map((step, index) => <Image key={step.name} src={step.image} alt="" fill sizes="(max-width: 900px) 1px, (max-width: 1280px) 48vw, 580px" className={active === index ? "is-current" : ""} style={{ objectPosition: step.position }} />)}
          </div>
          <div className="pz-journey-photo-caption"><span>{steps[active].caption}</span><span className="pz-journey-photo-index">0{active + 1}<i />04</span></div>
        </div>

        <ol className="pz-journey-chapters" ref={chapters}>
          {steps.map((step, index) => <li key={step.name} className={`pz-journey-chapter ${active === index ? "is-current" : ""}`}>
            <div className="pz-journey-mobile-photo"><Image src={step.image} alt={step.alt} fill sizes="(max-width: 640px) calc(100vw - 48px), (max-width: 900px) calc((100vw - 100px) / 2), 1px" style={{ objectPosition: step.position }} /></div>
            <div className="pz-journey-chapter-copy">
              <div className="pz-journey-chapter-label"><span>0{index + 1}</span><p>{step.name}</p></div>
              <h3>{step.title} <em>{step.accent}</em></h3>
              <p className="pz-journey-description">{step.description}</p>
              {expanded && <p className="pz-journey-detail">{step.detail}</p>}
            </div>
          </li>)}
        </ol>
      </div>

      <div className="pz-journey-footer">
        <div><p>Good care starts with a conversation.</p><Action source={expanded ? "journey-page" : "journey-home"}>Arrange your first pickup</Action></div>
        {expanded ? <Link className="pz-text-link" href="/pricing">Explore the rate card <ArrowUpRight size={17} aria-hidden="true" /></Link> : <Link className="pz-text-link" href="/how-it-works">Before your first pickup <ArrowUpRight size={17} aria-hidden="true" /></Link>}
      </div>
    </div>
  </section>;
}
