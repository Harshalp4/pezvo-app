import { ALL_FIELDS, CATEGORIES, OLD_IDS, SECTIONS, groupAnchor, resolveAnchor, validate, normalise } from './settings-schema';

describe('settings schema', () => {
  it('puts every card in exactly one category', () => {
    const placed = CATEGORIES.flatMap((c) => c.sections);
    expect(new Set(placed).size).toBe(placed.length);
    expect([...placed].sort()).toEqual(SECTIONS.map((s) => s.id).sort());
  });

  it('has unique setting keys', () => {
    const keys = ALL_FIELDS.map((f) => f.key);
    expect(new Set(keys).size).toBe(keys.length);
  });

  it('sends every old link and card id to a real category and anchor', () => {
    const anchors = new Set(SECTIONS.flatMap((s) => [s.id, ...s.groups.filter((g) => g.title).map((g) => groupAnchor(s.id, g.title!))]));
    for (const raw of [...Object.keys(OLD_IDS), ...SECTIONS.map((s) => s.id)]) {
      const r = resolveAnchor(raw);
      expect(r).withContext(raw).not.toBeNull();
      expect(anchors.has(r!.anchor)).withContext(`${raw} → ${r!.anchor}`).toBeTrue();
    }
    expect(resolveAnchor('coins')).toEqual({ slug: 'rewards', anchor: 'coin-conversion' });
    expect(resolveAnchor('referral')).toEqual({ slug: 'rewards', anchor: 'rewards--refer-earn' });
    expect(resolveAnchor('rewards')).toEqual({ slug: 'rewards', anchor: 'rewards' });
    expect(resolveAnchor('nope')).toBeNull();
  });

  it('accepts the defaults and still checks the old rules', () => {
    const m: Record<string, string> = {};
    for (const f of ALL_FIELDS) m[f.key] = normalise(f, undefined);
    expect(validate(m)).toBeNull();
    expect(validate({ ...m, cashback_percent: '120' })?.key).toBe('cashback_percent');
    expect(validate({ ...m, streak_rewards_rupees: '[1,x]' })?.key).toBe('streak_rewards_rupees');
    // Only the keys being saved are checked.
    expect(validate({ ...m, cashback_percent: '120' }, (k) => k === 'gst')).toBeNull();
  });
});
