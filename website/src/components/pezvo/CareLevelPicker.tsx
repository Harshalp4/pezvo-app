"use client";

import { useId } from "react";
import { Check, CircleCheck, CircleX } from "lucide-react";
import { badgeStyleOf, careRateRows, compareFeatureRows, exampleItems, levelBadge, levelFeatures, levelFromPrice, turnaroundLabel } from "@/lib/care-levels";
import type { CareLevel, Service } from "@/lib/types";

const rupees = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 2 });

/**
 * Regular / Premium / Premium Express choice for one service. A native radio
 * group inside a fieldset, so arrow keys, Tab and screen readers behave as
 * expected; the cards are the visible labels.
 */
export default function CareLevelPicker({ service, levels, value, onChange, label = "Choose your care level" }: {
  service: Service;
  levels: CareLevel[];
  value: string | null;
  onChange: (code: string) => void;
  label?: string;
}) {
  const name = useId();
  if (!levels.length) return null;
  const style = badgeStyleOf(service);
  // With a ribbon on any card, every card makes room for it so they line up.
  const ribbonLayout = style === "ribbon" && levels.some(l => levelBadge(l, style));
  return <fieldset className="pz-care-levels">
    <legend className="pz-care-levels-legend">{label}</legend>
    <div className="pz-care-levels-grid">
      {levels.map(level => {
        const checked = value === level.code;
        const ready = turnaroundLabel(level.turnaroundHours);
        const badge = levelBadge(level, style);
        return <label key={level.code} className={`pz-care-level${checked ? " is-checked" : ""}${ribbonLayout ? " has-ribbon" : ""}`}>
          <input type="radio" className="sr-only" name={name} value={level.code} checked={checked} onChange={() => onChange(level.code)} />
          {badge && style === "ribbon" && <span className={`pz-care-ribbon${level.code === "express" ? " is-gold" : ""}`}><span>{badge}</span></span>}
          <span className="pz-care-level-top">
            <strong>{level.name}</strong>
            {badge && style === "label" && <span className="pz-care-level-badge">{badge}</span>}
          </span>
          <span className="pz-care-level-price">From <b>₹{rupees.format(levelFromPrice(service, level.code))}</b></span>
          {levelFeatures(level).length
            ? <ul className="pz-care-level-features">{levelFeatures(level).map(f => <li key={f.label} className={f.included ? "is-in" : "is-out"}>
                {f.included ? <CircleCheck size={14} aria-hidden="true" /> : <CircleX size={14} aria-hidden="true" />}
                <span>{f.label}<span className="sr-only">{f.included ? " (included)" : " (not included)"}</span></span>
              </li>)}</ul>
            : level.benefits && <span className="pz-care-level-benefits">{level.benefits}</span>}
          {ready && <span className="pz-care-level-ready">{ready}</span>}
          <span className="pz-care-level-check" aria-hidden="true"><Check size={14} /></span>
        </label>;
      })}
    </div>
    <CareCompare service={service} levels={levels} />
  </fieldset>;
}

/** "Compare care levels": every feature, turnaround, two example prices and coins, side by side. */
function CareCompare({ service, levels }: { service: Service; levels: CareLevel[] }) {
  const rows = compareFeatureRows(levels);
  if (!rows.length) return null;
  const items = exampleItems(service);
  const priceOf = (item: string, code: string) => careRateRows(service, code).find(r => r.name === item)?.price;
  const hasImages = levels.some(l => !!l.imageUrl);
  const style = badgeStyleOf(service);
  return <details className="pz-care-compare">
    <summary>Compare care levels</summary>
    <div className="pz-care-compare-scroll">
      <table>
        <thead><tr><th scope="col"><span className="sr-only">Feature</span></th>{levels.map(l => {
          const badge = levelBadge(l, style);
          return <th key={l.code} scope="col">{l.name}{badge && <span className={style === "ribbon" ? `pz-care-compare-tab${l.code === "express" ? " is-gold" : ""}` : "pz-care-level-badge pz-care-compare-chip"}>{badge}</span>}</th>;
        })}</tr></thead>
        <tbody>
          {hasImages && <tr><th scope="row">Before / after</th>{levels.map(l => <td key={l.code}>{l.imageUrl
            // eslint-disable-next-line @next/next/no-img-element
            ? <img src={l.imageUrl} alt={`${l.name} before and after`} loading="lazy" />
            : "—"}</td>)}</tr>}
          {rows.map(r => <tr key={r.label}><th scope="row">{r.label}</th>{r.values.map((v, i) => <td key={levels[i].code}>
            {v === null ? <span aria-label="Not listed">—</span>
              : v ? <CircleCheck size={17} className="is-in" aria-label="Included" />
              : <CircleX size={17} className="is-out" aria-label="Not included" />}
          </td>)}</tr>)}
          <tr><th scope="row">Ready in</th>{levels.map(l => <td key={l.code}>{turnaroundLabel(l.turnaroundHours)?.replace("Ready in ", "") ?? "—"}</td>)}</tr>
          {items.map(item => <tr key={item}><th scope="row">{item}</th>{levels.map(l => {
            const p = priceOf(item, l.code);
            return <td key={l.code}><b>{p === undefined ? "—" : `₹${rupees.format(p)}`}</b></td>;
          })}</tr>)}
          <tr><th scope="row">Coins</th>{levels.map(l => <td key={l.code}>{l.coinMultiplier > 1 ? `${l.coinMultiplier}×` : "1×"}</td>)}</tr>
        </tbody>
      </table>
    </div>
    <p className="pz-care-compare-note">Final bill after the rider counts; you approve it.</p>
  </details>;
}
