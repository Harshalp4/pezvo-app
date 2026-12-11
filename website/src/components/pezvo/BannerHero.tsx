"use client";

import BrandDrop from "@/components/pezvo/BrandDrop";
import { type CSSProperties, useCallback, useEffect, useRef, useState } from "react";
import { ArrowDown, ArrowLeft, ArrowRight, ArrowUpRight, Pause, Play } from "lucide-react";
import { bannerLink, pickBannerImage, postBannerEvent, type Banner } from "@/lib/banners";
import { site } from "@/lib/site";
import Action from "./Action";

const SLIDE_MS = 8000;

/**
 * Home hero driven by admin → Banners (website surface). Only banners with a
 * picture or video reach here (see heroBanners); the page falls back to
 * CinematicHero when none are live. Desktop uses the wide crop, phones the
 * standard one. Impressions and taps go to the banner counters.
 */
export default function BannerHero({ banners }: { banners: Banner[] }) {
  const [active, setActive] = useState(0), [paused, setPaused] = useState(false), [hold, setHold] = useState(false), [reduce, setReduce] = useState(true);
  const seen = useRef(new Set<string>());
  const count = banners.length;
  const banner = banners[active];
  const choose = useCallback((i: number) => setActive((i + count) % count), [count]);

  useEffect(() => {
    const q = window.matchMedia("(prefers-reduced-motion: reduce)");
    const set = () => setReduce(q.matches); set(); q.addEventListener("change", set);
    return () => q.removeEventListener("change", set);
  }, []);
  useEffect(() => {
    if (!banner || seen.current.has(banner.id)) return;
    seen.current.add(banner.id);
    postBannerEvent(banner.id, "view");
  }, [banner]);
  useEffect(() => {
    if (count < 2 || paused || hold || reduce) return;
    const t = window.setTimeout(() => choose(active + 1), SLIDE_MS);
    return () => window.clearTimeout(t);
  }, [active, count, paused, hold, reduce, choose]);

  if (!banner) return null;
  const link = bannerLink(banner, site.url);
  return <section className="pz-hero pz-banner-hero" aria-roledescription={count > 1 ? "carousel" : undefined} aria-label="PEZVO highlights"
    onMouseEnter={() => setHold(true)} onMouseLeave={() => setHold(false)}
    onFocusCapture={() => setHold(true)} onBlurCapture={e => { if (!e.currentTarget.contains(e.relatedTarget)) setHold(false); }}>
    {banners.map((b, i) => {
      const wide = pickBannerImage(b, "desktop"), standard = pickBannerImage(b, "mobile");
      const video = b.mediaType === "video" && b.videoUrl && !reduce && i === active;
      return <div key={b.id} className={`pz-hero-scene ${i === active ? "is-active" : ""}`} aria-hidden={i !== active}
        style={{ background: `linear-gradient(120deg, ${b.gradientStart}, ${b.gradientEnd})` } as CSSProperties}>
        {(wide || standard) && <picture>
          {wide && <source media="(min-width: 641px)" srcSet={wide} />}
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={standard || wide || ""} alt="" loading={i === 0 ? "eager" : "lazy"} fetchPriority={i === 0 ? "high" : undefined} />
        </picture>}
        {video && <video src={b.videoUrl!} poster={standard || wide || undefined} muted playsInline loop autoPlay preload="auto" aria-hidden="true" />}
      </div>;
    })}
    <div className="pz-hero-shade" />
    <div className="pz-hero-top"><span>PREMIUM LAUNDRY & DRY CLEANING</span><span className="pz-hero-place"><i /> KALYAN DOMBIVLI</span></div>
    <div className="pz-hero-copy" key={banner.id} aria-live={hold || paused ? "polite" : "off"}>
      <p className="pz-eyebrow">PEZVO {banner.emoji ? <span aria-hidden="true">{banner.emoji}</span> : null}</p>
      <h1><span>{banner.title}</span></h1>
      {banner.subtitle && <p className="pz-hero-description">{banner.subtitle}</p>}
      <div className="pz-hero-actions">
        {link
          ? <a className="pz-button pz-button-light" href={link.href} {...(link.external ? { target: "_blank", rel: "noopener noreferrer" } : {})} onClick={() => postBannerEvent(banner.id, "click")}>Find out more<ArrowUpRight size={18} /></a>
          : <Action light source={`hero-banner-${active + 1}`}>Book pickup</Action>}
        <a href="#care-levels" className="pz-hero-secondary">Pick your care level <ArrowDown size={16} /></a>
      </div>
    </div>
    <div className="pz-hero-control-row"><p><span className="pz-gold"><BrandDrop /></span> Freshness, Delivered.</p>{count > 1 && <div className="pz-hero-arrows">
      <button aria-label="Previous slide" onClick={() => choose(active - 1)}><ArrowLeft size={17} /></button>
      <button aria-label={paused ? "Resume slides" : "Pause slides"} onClick={() => setPaused(!paused)}>{paused ? <Play size={15} /> : <Pause size={15} />}</button>
      <button aria-label="Next slide" onClick={() => choose(active + 1)}><ArrowRight size={17} /></button>
    </div>}</div>
    {count > 1 && <div className="pz-hero-progress" style={{ gridTemplateColumns: `repeat(${count}, minmax(0, 1fr))` }}>{banners.map((b, i) => <button key={b.id} className={i === active ? "is-active" : ""} aria-label={`Show slide ${i + 1}: ${b.title}`} aria-current={i === active ? "true" : undefined} onClick={() => choose(i)}><span className="pz-track"><span style={{ width: i <= active ? "100%" : "0%" }} /></span><span className="pz-scene-index">0{i + 1}</span><span>{b.title}</span></button>)}</div>}
  </section>;
}
