"use client";

import { createContext, useContext, type ReactNode } from "react";
import type { SiteConfig } from "@/lib/site-config";
import type { LeadServiceOption } from "@/lib/care-levels";

/**
 * Hands the server-fetched API settings (contact, hours, live services with their care levels)
 * to client components such as the callback modal and enquiry forms, so they
 * never carry their own copies.
 */
export type SiteData = { config: SiteConfig; services: LeadServiceOption[] };

const SiteConfigContext = createContext<SiteData | null>(null);

export function useSiteData(): SiteData {
  const ctx = useContext(SiteConfigContext);
  if (!ctx) throw new Error("useSiteData must be used inside <SiteConfigProvider>");
  return ctx;
}

export default function SiteConfigProvider({ value, children }: { value: SiteData; children: ReactNode }) {
  return <SiteConfigContext.Provider value={value}>{children}</SiteConfigContext.Provider>;
}
