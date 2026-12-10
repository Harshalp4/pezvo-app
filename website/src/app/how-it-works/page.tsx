import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import { ArrowUpRight } from "lucide-react";
import PageHeader from "@/components/ui/PageHeader";
import CareJourney from "@/components/pezvo/CareJourney";
import { Closing } from "@/components/pezvo/Sections";
import { getSiteConfig } from "@/lib/api";
import { turnaroundAnswer } from "@/lib/site-config";

export const revalidate = 300;

export const metadata: Metadata = {
  title: "How PEZVO works — from your doorstep and back",
  description: "Follow a garment through the PEZVO care journey. Explore pickup, collection, cleaning and delivery, and get ready for your first pickup.",
  alternates: { canonical: "/how-it-works" },
};

const questions = [
  ["How is my pickup confirmed?", "Choose “Book a pickup” and share your contact details, care needs and preferred time. Our team gets in touch to confirm availability, the collection details and pricing. Submitting a request does not confirm a booking."],
  ["When will I know the final price?", "Our rate card gives you an item-by-item starting point. The final price depends on your garment and its care needs, and is confirmed before cleaning."],
  ["When will my garments come back?", ""],
  ["Can you treat a delicate piece or a stubborn stain?", "Tell us about the fabric, care label, embellishments and any previous treatment. Our team assesses the garment and discusses suitable care and any limitations. Stain-removal results depend on the fabric and the stain."],
];

export default async function How() {
  const config = await getSiteConfig();
  const items = questions.map(([q, a]) => [q, q.startsWith("When will my garments") ? turnaroundAnswer(config) : a]);
  return <>
    <PageHeader kicker="EFFORTLESS, FROM START TO FINISH" lead="A little less laundry." accent="A lot more living." sub="A closer look at what happens between your doorstep and a freshly cared-for wardrobe." />
    <CareJourney expanded />
    <section className="pz-section"><div className="pz-container pz-preparation">
      <figure className="pz-preparation-photo"><Image src="/media/precision-press.webp" alt="A white shirt being carefully pressed by gloved hands" fill sizes="(max-width: 760px) 100vw, 42vw" /><figcaption>THE LITTLE DETAILS. ALWAYS CONSIDERED.</figcaption></figure>
      <div><p className="pz-eyebrow">BEFORE WE ARRIVE</p><h2>A little preparation.<br /><em>We’ll take it from there.</em></h2>
        <ol>
          <li><div><h3>Keep your favourites together.</h3><p>Set aside the pieces you’d like collected and empty pockets of personal belongings.</p></div></li>
          <li><div><h3>Tell us the little details.</h3><p>Point out stains, loose trims and special care instructions. Leave care labels attached where possible.</p></div></li>
          <li><div><h3>Have a date in mind?</h3><p>Share any deadline and your collection address. We’ll confirm availability and the expected return time with you.</p></div></li>
        </ol>
        <Link className="pz-text-link" href="/contact#coverage">Check pickup in your area <ArrowUpRight size={17} aria-hidden="true" /></Link>
      </div>
    </div></section>
    <section className="pz-section pz-journey-questions"><div className="pz-container">
      <div className="pz-section-heading"><div><p className="pz-eyebrow">YOUR FIRST PICKUP, MADE SIMPLE</p><h2>A few things,<br /><em>worth knowing.</em></h2></div><Link className="pz-text-link" href="/pricing">Explore the rate card <ArrowUpRight size={17} aria-hidden="true" /></Link></div>
      <div className="pz-faq">{items.map(([question, answer]) => <details key={question}><summary>{question}</summary><p>{answer}</p></details>)}</div>
      <div className="pz-journey-help"><p>A larger order, a team’s uniforms or linen for your business?</p><Link className="pz-text-link" href="/contact#business-enquiry">Let’s discuss your requirements <ArrowUpRight size={17} aria-hidden="true" /></Link></div>
    </div></section>
    <Closing />
  </>;
}
