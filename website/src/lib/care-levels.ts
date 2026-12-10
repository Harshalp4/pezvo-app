import type { CareBadgeStyle, CareLevel, CareLevelFeature, RateRow, Service } from "./types";

/**
 * Care levels (Regular / Premium / Premium Express) for services such as Steam
 * Press. Every name, benefit, price, turnaround and badge comes from
 * GET /api/services — nothing here is hard-coded. All fields are optional so
 * an API without care levels (or the static fallback) renders exactly as before.
 *
 * Kept free of runtime imports so tests/care-levels.cjs can transpile it alone.
 */

const isNum = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);

/** The customer-facing title: displayName when the API sends one, else the name. */
export function serviceTitle(service: Pick<Service, "name" | "displayName">): string {
  const display = typeof service.displayName === "string" ? service.displayName.trim() : "";
  return display || service.name;
}

/** Badge style for a service's levels: "ribbon" (default, also for unknown values), "label" or "none". */
export function badgeStyleOf(service: Pick<Service, "badgeStyle"> | null | undefined): CareBadgeStyle {
  const s = typeof service?.badgeStyle === "string" ? service.badgeStyle.trim().toLowerCase() : "";
  return s === "label" || s === "none" ? s : "ribbon";
}

/** The badge to show on [level] under [style]; null when hidden or there is none. */
export function levelBadge(level: Pick<CareLevel, "badgeText">, style: CareBadgeStyle): string | null {
  const t = typeof level.badgeText === "string" ? level.badgeText.trim() : "";
  return style === "none" || !t ? null : t;
}

/** Levels to offer, in sortOrder; empty when the service has none (or they are off). */
export function careLevelsOf(service: Service | null | undefined): CareLevel[] {
  if (!service || service.careLevelsEnabled !== true || !Array.isArray(service.careLevels)) return [];
  return service.careLevels
    .filter((l): l is CareLevel => !!l && typeof l.code === "string" && l.code.length > 0 && typeof l.name === "string")
    .slice()
    .sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0));
}

/** The level to pre-select: a valid requested code, else isDefault, else the first. */
export function initialCareLevel(service: Service | null | undefined, requested?: string | null): string | null {
  const levels = careLevelsOf(service);
  if (!levels.length) return null;
  if (requested && levels.some(l => l.code === requested)) return requested;
  return (levels.find(l => l.isDefault) ?? levels[0]).code;
}

/** Plain (pre care level) per-piece rows, sorted as the API orders garments. */
export function legacyRateRows(service: Service): RateRow[] {
  if (!service.garmentTypes?.length) {
    return [{ name: service.name, price: service.pricePerPiece }];
  }
  return service.garmentTypes
    .slice()
    .sort((a, b) => a.sortOrder - b.sortOrder)
    .map(g => ({ name: g.name, price: g.priceOverride ?? service.pricePerPiece }));
}

/**
 * Per-piece rows at a care level. Each item uses garmentType.carePrices[code];
 * an item without that price falls back to the level's pricePerPiece, then to
 * the plain price. An unknown level, or a service without levels, returns the
 * plain rows unchanged.
 */
export function careRateRows(service: Service, code?: string | null): RateRow[] {
  const level = code ? careLevelsOf(service).find(l => l.code === code) : undefined;
  if (!level) return legacyRateRows(service);
  if (!service.garmentTypes?.length) {
    return [{ name: service.name, price: isNum(level.pricePerPiece) ? level.pricePerPiece : service.pricePerPiece }];
  }
  return service.garmentTypes
    .slice()
    .sort((a, b) => a.sortOrder - b.sortOrder)
    .map(g => {
      const care = g.carePrices?.[level.code];
      const price = isNum(care) ? care
        : isNum(level.pricePerPiece) ? level.pricePerPiece
        : g.priceOverride ?? service.pricePerPiece;
      return { name: g.name, price };
    });
}

const cheapest = (rows: RateRow[]) => rows.reduce((min, r) => Math.min(min, r.price), Number.POSITIVE_INFINITY);

/** "From ₹X" at one level: the API's fromPrice, else the cheapest row at that level. */
export function levelFromPrice(service: Service, code: string): number {
  const level = careLevelsOf(service).find(l => l.code === code);
  if (level && isNum(level.fromPrice)) return level.fromPrice;
  return cheapest(careRateRows(service, code));
}

/**
 * "From ₹X" for a whole service. With care levels this is the lowest level's
 * from-price (the true floor a customer can book); otherwise the plain cheapest piece.
 */
export function serviceFromPrice(service: Service): number {
  const levels = careLevelsOf(service);
  if (!levels.length) return cheapest(legacyRateRows(service));
  return levels.reduce((min, l) => Math.min(min, levelFromPrice(service, l.code)), Number.POSITIVE_INFINITY);
}

/** "Ready in 48 hrs" from the level's turnaround; null when the API gives none. */
export function turnaroundLabel(hours: number | null | undefined): string | null {
  if (!isNum(hours) || hours <= 0) return null;
  return `Ready in ${hours} ${hours === 1 ? "hr" : "hrs"}`;
}

/** The level's ticks and crosses from the API (blank labels dropped). */
export function levelFeatures(level: CareLevel): CareLevelFeature[] {
  if (!Array.isArray(level.features)) return [];
  return level.features
    .filter(f => !!f && typeof f.label === "string" && f.label.trim().length > 0)
    .map(f => ({ label: f.label.trim(), included: f.included !== false }));
}

const everythingIn = /^everything in (.+)$/i;

/**
 * Features with "Everything in <Level>" expanded into that level's included
 * features (own lines first), for the comparison table.
 */
export function resolvedFeatures(level: CareLevel, levels: CareLevel[], seen: Set<string> = new Set([level.code])): CareLevelFeature[] {
  const out: CareLevelFeature[] = [];
  const labels = new Set<string>();
  const add = (f: CareLevelFeature) => { const k = f.label.toLowerCase(); if (!labels.has(k)) { labels.add(k); out.push(f); } };
  const inherited: CareLevelFeature[] = [];
  for (const f of levelFeatures(level)) {
    const m = everythingIn.exec(f.label);
    const base = m && f.included ? levels.find(l => l.name.toLowerCase() === m[1].trim().toLowerCase()) : undefined;
    if (base && !seen.has(base.code)) {
      seen.add(base.code);
      inherited.push(...resolvedFeatures(base, levels, seen).filter(x => x.included));
    } else add(f);
  }
  inherited.forEach(add);
  return out;
}

/** Comparison rows: every feature of any level; true / false / null (not listed) per level. */
export function compareFeatureRows(levels: CareLevel[]): { label: string; values: (boolean | null)[] }[] {
  const resolved = levels.map(l => resolvedFeatures(l, levels));
  const order: string[] = [];
  const seen = new Set<string>();
  for (const list of resolved) for (const f of list) {
    const k = f.label.toLowerCase();
    if (!seen.has(k)) { seen.add(k); order.push(f.label); }
  }
  return order.map(label => ({
    label,
    values: resolved.map(list => list.find(f => f.label.toLowerCase() === label.toLowerCase())?.included ?? null),
  }));
}

/** Two example items for the comparison: the first item and a pricier one (a saree when listed). */
export function exampleItems(service: Service): string[] {
  const rows = legacyRateRows(service);
  if (!service.garmentTypes?.length || !rows.length) return [];
  const first = rows[0].name;
  const others = rows.slice(1);
  const saree = others.find(r => /saree/i.test(r.name));
  const pricier = saree ?? others.slice().sort((a, b) => b.price - a.price)[0];
  return pricier ? [first, pricier.name] : [first];
}


/** The service the home page leads with: the first one (in API order) that offers care levels. */
export function featuredCareService(services: Service[]): Service | null {
  return services.find(s => careLevelsOf(s).length > 0) ?? null;
}

/** A service chip in the callback form: key name, customer title and its care levels. */
export type LeadServiceOption = { name: string; title: string; levels: { code: string; name: string }[]; defaultLevel: string | null };

const LEAD_SERVICE_MAX = 80;

/** Callback-form choices from GET /api/services, titled with displayName ("Ironing (Steam Press)"). */
export function leadServiceOptions(services: Service[]): LeadServiceOption[] {
  return services
    .map(s => ({
      name: s.name,
      title: serviceTitle(s),
      levels: careLevelsOf(s).map(l => ({ code: l.code, name: l.name })),
      defaultLevel: initialCareLevel(s),
    }))
    .filter(o => o.title.length <= LEAD_SERVICE_MAX);
}

/** The option a seed points at, by key name or customer title. */
export function findLeadService(options: LeadServiceOption[], seed?: string | null): LeadServiceOption | undefined {
  const s = (seed || "").trim().toLowerCase();
  return s ? options.find(o => o.name.toLowerCase() === s || o.title.toLowerCase() === s) : undefined;
}

/**
 * The lead's service text: "Ironing (Steam Press) · Premium" when a level is
 * chosen, else the title. Never longer than the API's 80-character limit.
 */
export function leadServiceLabel(option: LeadServiceOption, levelCode?: string | null): string {
  const level = levelCode ? option.levels.find(l => l.code === levelCode) : undefined;
  const label = level ? `${option.title} · ${level.name}` : option.title;
  return label.length <= LEAD_SERVICE_MAX ? label : option.title.slice(0, LEAD_SERVICE_MAX);
}
