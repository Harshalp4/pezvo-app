import type { Metadata, Viewport } from "next";
import "./globals.css";
import "./pezvo.css";
import "./brand.css";
import CallbackProvider from "@/components/CallbackProvider";
import Header from "@/components/layout/Header";
import Footer from "@/components/layout/Footer";
import MobileBar from "@/components/layout/MobileBar";
import OfferStrip from "@/components/layout/OfferStrip";
import SiteConfigProvider from "@/components/SiteConfigProvider";
import { site } from "@/lib/site";
import { leadServiceOptions } from "@/lib/care-levels";
import { getFestival, getServices, getSiteConfig, getWebBanners } from "@/lib/api";
export const metadata: Metadata = {
  metadataBase: new URL(site.url),
  title: { default: "PEZVO — Freshness, Delivered. | Premium Laundry & Dry Cleaning", template: "%s | PEZVO" },
  description: site.description, applicationName: "PEZVO", alternates: { canonical: "/" },
  icons: { icon: "/brand/pezvo-icon-droplet.webp", apple: "/brand/pezvo-icon-droplet.png" },
  openGraph: { type: "website", locale: "en_IN", siteName: "PEZVO", title: "PEZVO — Freshness, Delivered.", description: site.description, images: [{ url: "/opengraph-image", width: 1200, height: 630, alt: "PEZVO Premium Laundry & Dry Cleaning" }] },
  twitter: { card: "summary_large_image", title: "PEZVO — Freshness, Delivered.", images: ["/opengraph-image"] },
  robots: { index: !!process.env.NEXT_PUBLIC_SITE_URL, follow: !!process.env.NEXT_PUBLIC_SITE_URL },
};
export const viewport: Viewport = { themeColor: "#073D4B", width: "device-width", initialScale: 1 };
export default async function RootLayout({ children }: { children: React.ReactNode }) {
  // All API-owned settings for the shell, cached for 5 minutes (ISR).
  const [config, { services }, festival, banners] = await Promise.all([getSiteConfig(), getServices(), getFestival(), getWebBanners()]);
  const leadServices = leadServiceOptions(services);
  // Local laundry business. alternateName covers how people mistype the brand
  // ("pezo", "peiso") so Google can tie those searches to Pezvo.
  const organization = {
    "@context": "https://schema.org", "@type": "DryCleaningOrLaundry", "@id": `${site.url}/#business`,
    name: "PEZVO", alternateName: ["Pezvo", "Pezvo Laundry", "Pezvo Laundry & Dry Cleaning", "Pezo", "Peiso"],
    url: site.url, logo: `${site.url}/brand/pezvo-logo-droplet.png`, image: `${site.url}/brand/pezvo-logo-droplet.png`,
    slogan: site.promise, description: site.description, telephone: config.phones[0], ...(config.email ? { email: config.email } : {}),
    address: { "@type": "PostalAddress", streetAddress: `${site.address.line1}, ${site.address.line2}`, addressLocality: `${site.address.locality}, ${site.address.city}`, addressRegion: "Maharashtra", postalCode: site.address.pincode, addressCountry: "IN" },
    areaServed: ["Nerul", "Vashi", "Kharghar", "Panvel", "Navi Mumbai"].map((name) => ({ "@type": "Place", name })),
    priceRange: "₹₹",
    sameAs: ["https://play.google.com/store/apps/details?id=com.pezvo.customer"],
  };
  return <html lang="en-IN"><body>
    <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(organization).replace(/</g, "\\u003c") }} />
    <a className="skip-link" href="#main">Skip to content</a>
    <SiteConfigProvider value={{ config, services: leadServices }}><CallbackProvider><OfferStrip festival={festival} banners={banners} announcement={config.announcement} /><Header /><main id="main">{children}</main><Footer config={config} /><MobileBar /></CallbackProvider></SiteConfigProvider>
  </body></html>;
}
