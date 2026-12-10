import BrandDrop from "@/components/pezvo/BrandDrop";
import Link from "next/link";
import { ArrowUpRight } from "lucide-react";
import CinematicHero from "@/components/pezvo/CinematicHero";
import BannerHero from "@/components/pezvo/BannerHero";
import { Introduction, SignatureServices, Closing } from "@/components/pezvo/Sections";
import CareJourney from "@/components/pezvo/CareJourney";
import CareStory from "@/components/pezvo/CareStory";
import HomeCareLevels from "@/components/home/HomeCareLevels";
import PincodeCheck from "@/components/home/PincodeCheck";
import { getServices, getZones, getTestimonials, getWebBanners, fromPrice } from "@/lib/api";
import { featuredCareService, serviceTitle } from "@/lib/care-levels";
import { heroBanners } from "@/lib/banners";
export const revalidate = 300;

/**
 * Home, in the order of the agreed wireframe (care-tiers-wireframe.html, "4 · Website home"):
 *   1. hero: admin → Banners (website surface, with a picture or video); CinematicHero when none are live
 *   2. pick your care level → switching price list → pincode / callback / app
 *   3. the brand sections
 */
export default async function Home(){
  const [{services,live},{zones},reviews,banners]=await Promise.all([getServices(),getZones(),getTestimonials(),getWebBanners()]);
  const slides=heroBanners(banners);
  const care=featuredCareService(services);
  return <>
{slides.length?<BannerHero banners={slides}/>:<CinematicHero/>}
{care
  ?<HomeCareLevels service={care} live={live} zones={zones.map(z=>z.name)}/>
  :<section className="pz-section pz-pricing-preview" id="care-levels"><div className="pz-container"><div className="pz-section-heading"><div><p className="pz-eyebrow">GOOD CARE. CLEAR PRICES.</p><h2>A little luxury.<br/><em>Without the guesswork.</em></h2></div><div><p>Know what you’re paying for.<br/>Final prices confirmed before cleaning.</p><Link className="pz-text-link" href="/pricing">See the complete rate card <ArrowUpRight size={17}/></Link></div></div><div className="pz-price-list">{services.slice(0,3).map((s,i)=><Link href={`/pricing?service=${encodeURIComponent(s.name)}`} key={s.id}><span className="pz-price-index">0{i+1}</span><h3>{serviceTitle(s)}</h3><span>from <b>₹{fromPrice(s)}</b> / piece</span><ArrowUpRight size={25}/></Link>)}</div>{!live&&<p className="pz-note">Indicative prices from the existing rate card. Please confirm current pricing with our team.</p>}<div className="pz-coverage-form pz-home-pin-only"><h3>Do we collect near you?</h3><PincodeCheck variant="panel" source="pezvo-home-coverage"/></div></div></section>}
<div className="pz-promise-strip"><span>Considered garment care</span><i><BrandDrop /></i><span>Pickup at your doorstep</span><i><BrandDrop /></i><span>Priced by the piece</span><i><BrandDrop /></i><span>Freshness, Delivered.</span></div>
<Introduction/><SignatureServices services={services}/><CareJourney/><CareStory/>
{reviews.length>0&&<section className="pz-section"><div className="pz-container"><p className="pz-eyebrow">FROM OUR CUSTOMERS</p><h2>Care that people<br/><em>come back for.</em></h2><div className="pz-reviews">{reviews.slice(0,3).map((r,i)=><blockquote key={i}><p>“{r.quote}”</p><cite>{r.author}</cite></blockquote>)}</div></div></section>}
<Closing/>
</>;}
