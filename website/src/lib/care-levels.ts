import type { CareLevel, RateRow, Service } from "./types";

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
