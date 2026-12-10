// Every website enquiry is relayed to PEZVO's POST /api/leads. All network calls are mocked.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),ts=require('typescript');
const compile=f=>ts.transpileModule(fs.readFileSync(f,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
const leadBox={exports:{},URLSearchParams};vm.runInNewContext(compile('src/lib/lead.ts'),leadBox);const lead=leadBox.exports;
const routeCode=compile('src/app/api/lead/route.ts');
const NextResponse={json:(body,options)=>({body,status:options?.status||200})};
async function run(body,{responses=[],env={NEXT_PUBLIC_PEZVO_API_BASE_URL:'https://api.example.test/'},origin}={}){
 const calls=[];
 const box={exports:{},require:m=>m==='next/server'?{NextResponse}:m==='@/lib/lead'?lead:assert.fail('unexpected import '+m),process:{env},AbortSignal,URL,
  fetch:async(url,options)=>{calls.push({url,options,body:JSON.parse(options.body)});const r=responses[calls.length-1];if(r==='throw')throw Error('Network failure');return {ok:r.status<300,status:r.status,json:async()=>{if(r.body===undefined)throw Error('not json');return r.body;}};}};
 vm.runInNewContext(routeCode,box);
 const req={url:'https://pezvo.in/api/lead',headers:{get:k=>k==='origin'?origin??null:null},json:async()=>{if(body==='bad')throw Error('bad');return body;}};
 return {result:await box.exports.POST(req),calls};
}
const saved={status:200,body:{success:true,data:{ok:true}}};
(async()=>{
 const valid={name:' Synthetic test ',phone:'+91 90000 00000',pincode:'400706',service:'Steam Press',preferredSlot:'Evening',notes:'Two shirts',source:'pricing',utm:'utm_source=ig&utm_campaign=diwali&email=a@b.c',hp:''};
 let r=await run(valid,{responses:[saved],origin:'https://pezvo.in'});
 assert.equal(r.result.status,200);assert.equal(r.result.body.ok,true);assert.equal(r.calls.length,1);
 assert.equal(r.calls[0].url,'https://api.example.test/api/leads');assert.equal(r.calls[0].options.method,'POST');
 // Exact CreateLeadRequest shape and normalisation.
 assert.deepEqual(Object.keys(r.calls[0].body).sort(),['area','hp','name','notes','phone','pincode','preferredSlot','service','source','utm']);
 assert.deepEqual({...r.calls[0].body},{name:'Synthetic test',phone:'9000000000',pincode:'400706',area:null,service:'Steam Press',preferredSlot:'Evening',notes:'Two shirts',source:'pricing',utm:'utm_source=ig&utm_campaign=diwali',hp:''});
 // Never fake success: only an API success body counts.
 assert.equal((await run(valid,{responses:[{status:200,body:{success:false}}]})).result.status,502);
 assert.equal((await run(valid,{responses:[{status:500}]})).result.status,502);
 assert.equal((await run(valid,{responses:['throw']})).result.status,502);
 r=await run(valid,{responses:[{status:400,body:{success:false,message:'Please check the details',errors:['Phone must be 10 digits']}}]});assert.equal(r.result.status,400);assert.match(r.result.body.message,/Phone must be 10 digits/);
 assert.equal((await run(valid,{responses:[{status:429}]})).result.status,429);
 // Not configured: honest 503, no call.
 r=await run(valid,{env:{}});assert.equal(r.result.status,503);assert.equal(r.calls.length,0);assert.equal(r.result.body.ok,false);
 // Cross-site posts refused.
 r=await run(valid,{origin:'https://evil.example'});assert.equal(r.result.status,403);assert.equal(r.calls.length,0);
 // Invalid input never reaches the API (limits mirror CreateLeadRequestValidator).
 for(const body of ['bad',null,[],{name:123,phone:'9000000000'},{...valid,name:''},{...valid,name:'a'.repeat(101)},{...valid,phone:'bad'},{...valid,phone:'900000000'},{...valid,pincode:'400'},{...valid,notes:'a'.repeat(1001)},{...valid,area:'a'.repeat(121)},{...valid,service:'a'.repeat(81)},{...valid,preferredSlot:'a'.repeat(41)}]){r=await run(body);assert.equal(r.result.status,400,JSON.stringify(body)?.slice(0,40));assert.equal(r.calls.length,0);}
 // Honeypot: looks like success to the bot, nothing forwarded.
 r=await run({...valid,hp:'bot'});assert.equal(r.calls.length,0);assert.equal(r.result.status,200);
 // Campaign helpers.
 assert.equal(lead.mergeCampaign('utm_source=blog','diwali-2026','silk-care'),'utm_source=blog&utm_campaign=diwali-2026&utm_content=silk-care');
 assert.equal(lead.mergeCampaign('utm_campaign=paid','other',''),'utm_campaign=paid');
 assert.equal(lead.mergeCampaign('','98765432101','<x>'),'');
 assert.equal(lead.normalizePhone('09876543210'),'9876543210');
 assert.equal(lead.buildLeadRequest({name:'A',phone:'9000000000'}).request.source,'website');
 console.log('PASS lead API: exact CreateLeadRequest payload to /api/leads, success only on API confirmation, upstream 400/429/5xx/network errors, offline mode, origin check, API limits, honeypot and campaign labels. All requests mocked.');
})().catch(e=>{console.error(e);process.exit(1);});
