"use client";

import Link from "next/link";
import { useState } from "react";
import { ArrowUpRight } from "lucide-react";
import Action from "@/components/pezvo/Action";
import CareLevelPicker from "@/components/pezvo/CareLevelPicker";
import { careLevelsOf, initialCareLevel, levelFromPrice, serviceTitle } from "@/lib/care-levels";
import type { Service } from "@/lib/types";

const rupees = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 2 });

/** Services page: rate line and links for a service with care levels, plus the level picker. */
export default function ServiceCareChoice({ service, live }: { service: Service; live: boolean }) {
  const levels = careLevelsOf(service);
  const [level, setLevel] = useState(() => initialCareLevel(service));
  if (!levels.length || !level) return null;
  const pricing = `/pricing?service=${encodeURIComponent(service.name)}&care=${encodeURIComponent(level)}`;
  return <>
    <CareLevelPicker service={service} levels={levels} value={level} onChange={setLevel} label={`Choose your ${serviceTitle(service)} care level`} />
    <p className="pz-service-rate" aria-live="polite">From ₹{rupees.format(levelFromPrice(service, level))} per piece {!live && <small>· indicative rate</small>}</p>
    <div className="pz-service-links"><Action source={`service-${service.name}`}>Arrange a pickup</Action><Link className="pz-text-link" href={pricing}>View prices <ArrowUpRight size={16} /></Link></div>
  </>;
}
