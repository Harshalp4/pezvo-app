const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict'), ts = require('typescript');
const load = (file) => {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const ctx = { exports: {}, require: () => ({}) }; vm.runInNewContext(code, ctx); return ctx.exports;
};
const { careLevelsOf, initialCareLevel, careRateRows, legacyRateRows, levelFromPrice, serviceFromPrice, serviceTitle, turnaroundLabel, levelFeatures, resolvedFeatures, compareFeatureRows, exampleItems, badgeStyleOf, levelBadge, featuredCareService, leadServiceOptions, findLeadService, leadServiceLabel } = load('src/lib/care-levels.ts');
const plain = (o) => o && JSON.parse(JSON.stringify(o));

const level = (code, name, extra) => ({ id: code, code, name, benefits: null, priceMultiplier: 1, turnaroundHours: 48, coinMultiplier: 1, isDefault: false, badgeText: null, sortOrder: 0, pricePerPiece: 0, fromPrice: 0, ...extra });
const press = {
  id: 's', name: 'Steam Press', displayName: 'Ironing (Steam Press)', description: null, category: 'clothes', pricePerPiece: 19, iconUrl: null, emoji: null, sortOrder: 2, treatments: [],
  careLevelsEnabled: true,
  careLevels: [
    level('express', 'Premium Express', { sortOrder: 3, turnaroundHours: 24, pricePerPiece: 32, fromPrice: 32 }),
    level('regular', 'Regular', { sortOrder: 1, pricePerPiece: 15, fromPrice: 15 }),
    level('premium', 'Premium', { sortOrder: 2, isDefault: true, badgeText: 'Most chosen', pricePerPiece: 22, fromPrice: 22 }),
  ],
  garmentTypes: [
    { id: 'j', name: 'Jeans', emoji: null, priceOverride: 29, sortOrder: 2, carePrices: { regular: 23, premium: 33, express: 49 } },
    { id: 'sh', name: 'Shirt', emoji: null, priceOverride: 19, sortOrder: 1, carePrices: { regular: 15, premium: 22, express: 32 } },
  ],
};
const legacy = { ...press, displayName: undefined, careLevelsEnabled: undefined, careLevels: undefined,
  garmentTypes: press.garmentTypes.map(({ carePrices, ...g }) => g) };

// Ordering, default and requested level.
assert.deepEqual(careLevelsOf(press).map(l => l.code), ['regular', 'premium', 'express']);
assert.equal(initialCareLevel(press), 'premium', 'isDefault is pre-selected');
assert.equal(initialCareLevel(press, 'express'), 'express', 'a valid ?care= wins');
assert.equal(initialCareLevel(press, 'gold'), 'premium', 'unknown code falls back to the default');
assert.equal(initialCareLevel({ ...press, careLevels: press.careLevels.map(l => ({ ...l, isDefault: false })) }), 'regular', 'no default → first by sortOrder');
console.log('PASS care level ordering and pre-selection');

// The price switch.
assert.deepEqual(plain(careRateRows(press, 'regular')), [{ name: 'Shirt', price: 15 }, { name: 'Jeans', price: 23 }]);
assert.deepEqual(plain(careRateRows(press, 'premium')), [{ name: 'Shirt', price: 22 }, { name: 'Jeans', price: 33 }]);
assert.deepEqual(plain(careRateRows(press, 'express')), [{ name: 'Shirt', price: 32 }, { name: 'Jeans', price: 49 }]);
assert.deepEqual(plain(careRateRows(press, null)), [{ name: 'Shirt', price: 19 }, { name: 'Jeans', price: 29 }], 'no level → plain prices');
assert.deepEqual(plain(careRateRows(press, 'gold')), plain(careRateRows(press, null)), 'unknown level → plain prices');
console.log('PASS careRateRows switches the item prices per level');

// Missing fields.
const partial = { ...press, garmentTypes: [{ ...press.garmentTypes[1], carePrices: null }, { ...press.garmentTypes[0], carePrices: { regular: 23 } }] };
assert.deepEqual(plain(careRateRows(partial, 'premium')), [{ name: 'Shirt', price: 22 }, { name: 'Jeans', price: 22 }], 'missing carePrices → level pricePerPiece');
const noLevelRate = { ...partial, careLevels: partial.careLevels.map(l => ({ ...l, pricePerPiece: undefined })) };
assert.deepEqual(plain(careRateRows(noLevelRate, 'premium')), [{ name: 'Shirt', price: 19 }, { name: 'Jeans', price: 29 }], 'then the plain price');
assert.deepEqual(plain(careRateRows({ ...press, garmentTypes: [] }, 'express')), [{ name: 'Steam Press', price: 32 }], 'no garment types → level pricePerPiece');
assert.deepEqual(plain(careRateRows(legacy, 'premium')), plain(legacyRateRows(legacy)), 'API without care fields renders as today');
assert.deepEqual(plain(careRateRows({ ...press, careLevelsEnabled: false }, 'premium')), [{ name: 'Shirt', price: 19 }, { name: 'Jeans', price: 29 }], 'levels switched off');
assert.deepEqual(plain(careLevelsOf(legacy)), []);
assert.deepEqual(plain(careLevelsOf({ ...press, careLevels: null })), []);
assert.deepEqual(plain(careLevelsOf(null)), []);
assert.equal(initialCareLevel(legacy), null);
console.log('PASS missing or switched-off care fields fall back to the plain rate card');

// From prices and titles.
assert.equal(levelFromPrice(press, 'premium'), 22);
assert.equal(levelFromPrice({ ...press, careLevels: press.careLevels.map(l => ({ ...l, fromPrice: undefined })) }, 'express'), 32, 'computed when fromPrice is missing');
assert.equal(serviceFromPrice(press), 15, 'service "from" is the lowest level');
assert.equal(serviceFromPrice(legacy), 19, 'plain cheapest piece without levels');
assert.equal(serviceTitle(press), 'Ironing (Steam Press)');
assert.equal(serviceTitle(legacy), 'Steam Press');
assert.equal(serviceTitle({ name: 'Dry Clean', displayName: '  ' }), 'Dry Clean');
assert.equal(turnaroundLabel(48), 'Ready in 48 hrs');
assert.equal(turnaroundLabel(null), null);
assert.equal(turnaroundLabel(undefined), null);
console.log('PASS from prices, display titles and turnaround labels');

// The committed fallback mirrors the seeded defaults: round(price × multiplier), half away from zero.
const fb = fs.readFileSync('src/lib/fallback.ts', 'utf8');
const at = fb.indexOf('= [', fb.indexOf('export const FALLBACK_SERVICES')) + 2;
const services = JSON.parse(fb.slice(at, fb.indexOf('\n];', at) + 2));
const fpress = services.find(s => s.name === 'Steam Press');
assert.equal(fpress.displayName, 'Ironing (Steam Press)');
assert.equal(initialCareLevel(fpress), 'premium');
assert.deepEqual(careLevelsOf(fpress).map(l => [l.name, l.turnaroundHours, l.badgeText]), [['Regular', 48, null], ['Premium', 48, 'Recommended'], ['Premium Express', 24, 'Fastest · 24 hrs']]);
assert.equal(fpress.badgeStyle, 'ribbon');
const halfUp = (v) => Math.floor(v + 0.5 + 1e-9);
for (const l of fpress.careLevels) {
  for (const g of fpress.garmentTypes) assert.equal(g.carePrices[l.code], halfUp(g.priceOverride * l.priceMultiplier), `${g.name} ${l.code}`);
  assert.equal(l.fromPrice, Math.min(...fpress.garmentTypes.map(g => g.carePrices[l.code])));
}
assert.deepEqual(plain(careRateRows(fpress, 'premium')).find(r => r.name === 'Shirt'), { name: 'Shirt', price: 22 });
assert.ok(services.filter(s => s.name !== 'Steam Press').every(s => careLevelsOf(s).length === 0), 'other services unchanged');
console.log('PASS fallback Steam Press care levels match the seeded defaults');

// Ticks and crosses + the comparison table come from the API features.
{
  const f = (o) => Object.entries(o).map(([label, included]) => ({ label, included }));
  const levels = [
    level('regular', 'Regular', { sortOrder: 1, features: f({ 'Dry iron': true, Folded: true, 'Steam press': false, Hangers: false }) }),
    level('premium', 'Premium', { sortOrder: 2, features: f({ 'Steam press': true, 'Crisp collar & cuffs': true }) }),
    level('express', 'Premium Express', { sortOrder: 3, features: f({ 'Everything in Premium': true, 'Ready in 24 hrs': true }) }),
  ];
  assert.deepEqual(plain(levelFeatures(level('x', 'X', { features: [{ label: ' ', included: true }, { label: 'Hangers', included: false }] }))), [{ label: 'Hangers', included: false }]);
  assert.deepEqual(plain(levelFeatures(level('x', 'X'))), [], 'older API: no features');
  assert.deepEqual(plain(resolvedFeatures(levels[2], levels)).map(x => x.label), ['Ready in 24 hrs', 'Steam press', 'Crisp collar & cuffs'], 'Everything in Premium expands');
  const rows = plain(compareFeatureRows(levels));
  assert.deepEqual(rows.map(r => r.label), ['Dry iron', 'Folded', 'Steam press', 'Hangers', 'Crisp collar & cuffs', 'Ready in 24 hrs']);
  assert.deepEqual(rows.find(r => r.label === 'Steam press').values, [false, true, true]);
  assert.deepEqual(rows.find(r => r.label === 'Dry iron').values, [true, null, null]);
  const withSaree = { ...press, garmentTypes: [...press.garmentTypes, { id: 'sa', name: 'Saree', emoji: null, priceOverride: 59, sortOrder: 3 }] };
  assert.deepEqual(plain(exampleItems(withSaree)), ['Shirt', 'Saree']);
  assert.deepEqual(plain(exampleItems(press)), ['Shirt', 'Jeans']);
  console.log('PASS care level features and comparison rows');
}

// Badge style: ribbon by default, label or none from the admin.
{
  assert.equal(badgeStyleOf(press), 'ribbon', 'older API without badgeStyle → ribbon');
  assert.equal(badgeStyleOf({ badgeStyle: 'Label' }), 'label');
  assert.equal(badgeStyleOf({ badgeStyle: 'none' }), 'none');
  assert.equal(badgeStyleOf({ badgeStyle: 'banner' }), 'ribbon');
  assert.equal(badgeStyleOf(null), 'ribbon');
  assert.equal(levelBadge({ badgeText: 'Recommended' }, 'ribbon'), 'Recommended');
  assert.equal(levelBadge({ badgeText: 'Recommended' }, 'label'), 'Recommended');
  assert.equal(levelBadge({ badgeText: 'Recommended' }, 'none'), null, 'none hides every badge');
  assert.equal(levelBadge({ badgeText: '  ' }, 'ribbon'), null);
  assert.equal(levelBadge({ badgeText: null }, 'label'), null);
  console.log('PASS care level badge style');
}

// Home page and callback form helpers.
{
  const dry = { ...legacy, id: 'd', name: 'Dry Clean', displayName: null };
  assert.equal(featuredCareService([dry, press]).name, 'Steam Press', 'first service with levels leads the home page');
  assert.equal(featuredCareService([dry, legacy]), null, 'no levels → none');
  const options = plain(leadServiceOptions([dry, press]));
  assert.deepEqual(options[0], { name: 'Dry Clean', title: 'Dry Clean', levels: [], defaultLevel: null });
  assert.equal(options[1].title, 'Ironing (Steam Press)', 'chips use displayName');
  assert.deepEqual(options[1].levels.map(l => l.name), ['Regular', 'Premium', 'Premium Express']);
  assert.equal(options[1].defaultLevel, 'premium', 'the API pre-selected level');
  assert.equal(findLeadService(options, 'Steam Press').title, 'Ironing (Steam Press)', 'seed by key name');
  assert.equal(findLeadService(options, 'ironing (steam press)').name, 'Steam Press', 'seed by title');
  assert.equal(findLeadService(options, 'Nope'), undefined);
  assert.equal(findLeadService(options, undefined), undefined);
  assert.equal(leadServiceLabel(options[1], 'express'), 'Ironing (Steam Press) · Premium Express');
  assert.equal(leadServiceLabel(options[1], null), 'Ironing (Steam Press)');
  assert.equal(leadServiceLabel(options[1], 'gold'), 'Ironing (Steam Press)', 'unknown level → title only');
  assert.equal(leadServiceLabel(options[0], 'premium'), 'Dry Clean');
  const long = { ...options[1], title: 'x'.repeat(75) };
  assert.equal(leadServiceLabel(long, 'premium'), 'x'.repeat(75), 'never over the 80-character API limit');
  assert.equal(leadServiceOptions([{ ...press, displayName: 'y'.repeat(81) }]).length, 0, 'over-long titles are not offered');
  console.log('PASS home care service and callback form options');
}
