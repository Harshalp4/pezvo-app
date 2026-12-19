// Live config wins field by field; the fallback fills only missing/invalid keys.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),ts=require('typescript');
const code=ts.transpileModule(fs.readFileSync('src/lib/site-config.ts','utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
const box={exports:{}};vm.runInNewContext(code,box);const c=box.exports;
const fallback={live:false,phones:['+918828676480','+919326954087'],whatsapp:'918828676480',email:'',hoursOpen:'09:00',hoursClose:'21:00',deliveryHours:{standard:48,express:24,specialty:72},expressCharge:0,announcement:'',logoUrl:''};
let r=c.parseSiteConfig(null,fallback);assert.equal(r.live,false);assert.deepEqual([...r.phones],fallback.phones);
r=c.parseSiteConfig({contact_phone:'+91 77777 12345',contact_email:'Hello@pezvo.in',operating_start:'08:00',operating_end:'20:30',delivery_hours_standard:'36',delivery_hours_express:'12',delivery_hours_specialty:'96',express_charge:'40',announcement_text:' Closed on Diwali '},fallback);
assert.equal(r.live,true);assert.deepEqual([...r.phones],['+917777712345']);assert.equal(r.whatsapp,'917777712345');assert.equal(r.email,'hello@pezvo.in');
assert.equal(c.hoursDisplay(r),'8am–8:30pm, every day');assert.deepEqual({...r.deliveryHours},{standard:36,express:12,specialty:96});assert.equal(r.expressCharge,40);assert.equal(r.announcement,'Closed on Diwali');
// Seed placeholders and foreign-domain emails are not published.
r=c.parseSiteConfig({contact_phone:'+919876543210',contact_email:'support@pezvo.com',operating_start:'bad',delivery_hours_standard:'0'},fallback);
assert.deepEqual([...r.phones],fallback.phones);assert.equal(r.email,'');assert.equal(r.hoursOpen,'09:00');assert.equal(r.deliveryHours.standard,48);assert.equal(r.live,true);
assert.equal(c.displayPhone('+918828676480'),'+91 88286 76480');
assert.match(c.turnaroundAnswer({deliveryHours:{standard:48,express:24,specialty:72},expressCharge:30}),/48 hours.*24 hours for an extra ₹30.*72 hours/);
assert.doesNotMatch(c.turnaroundAnswer({deliveryHours:{standard:48,express:24,specialty:72},expressCharge:0}),/extra/);
assert.equal(c.whatsappHref({whatsapp:'918828676480'},'Hi & bye'),'https://wa.me/918828676480?text=Hi%20%26%20bye');
console.log('PASS site config: live values win, per-field fallback for missing/invalid keys, placeholder phone and off-domain email rejected, templated turnaround copy.');
