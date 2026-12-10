"use client";

import { useId } from "react";
import { Check } from "lucide-react";
import { levelFromPrice, turnaroundLabel } from "@/lib/care-levels";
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
  return <fieldset className="pz-care-levels">
    <legend className="pz-care-levels-legend">{label}</legend>
    <div className="pz-care-levels-grid">
      {levels.map(level => {
        const checked = value === level.code;
        const ready = turnaroundLabel(level.turnaroundHours);
        return <label key={level.code} className={`pz-care-level${checked ? " is-checked" : ""}`}>
          <input type="radio" className="sr-only" name={name} value={level.code} checked={checked} onChange={() => onChange(level.code)} />
          <span className="pz-care-level-top">
            <strong>{level.name}</strong>
            {level.badgeText && <span className="pz-care-level-badge">{level.badgeText}</span>}
          </span>
          <span className="pz-care-level-price">From <b>₹{rupees.format(levelFromPrice(service, level.code))}</b></span>
          {level.benefits && <span className="pz-care-level-benefits">{level.benefits}</span>}
          {ready && <span className="pz-care-level-ready">{ready}</span>}
          <span className="pz-care-level-check" aria-hidden="true"><Check size={14} /></span>
        </label>;
      })}
    </div>
  </fieldset>;
}
