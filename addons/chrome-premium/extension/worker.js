// SPDX-License-Identifier: GPL-3.0-only
'use strict';
// The desktop app owns the subscription and the shared proxy's lifetime.
// No secret is read. The only discovery request is a GET on loopback.
const LOCAL = '127.0.0.1';
const ROUTER = '192.168.1.1';
const ROUTER_PORT = 17891;
const API = 'http://127.0.0.1:49490/api/v1/ping';
const WATCH = 'amnezia-local';
const SCOPE = 'regular_only';
const proxy = chrome.proxy.settings;
const owned = s => s.levelOfControl === 'controlled_by_this_extension';
const editable = s => owned(s) || s.levelOfControl === 'controllable_by_this_extension';
const valid = n => Number.isInteger(n) && n >= 1024 && n <= 65535 && n !== 49490;
const privacy = [
  [chrome.privacy.network.webRTCIPHandlingPolicy,'disable_non_proxied_udp'],
  [chrome.privacy.network.networkPredictionEnabled,false]
].filter(([s])=>s);

function call(setting, action, arg){
  return new Promise((resolve,reject)=>{
    setting[action](arg,result=>{
      if(chrome.runtime.lastError) reject(new Error('setting'));
      else resolve(result);
    });
  });
}
const read = s => call(s,'get',{incognito:false});
const write = (s,value) => call(s,'set',{scope:SCOPE,value});
const clear = s => call(s,'clear',{scope:SCOPE});
async function discover(){
  try {
    const res = await fetch(API, {
      method:'GET', cache:'no-store', credentials:'omit', redirect:'error',
      referrerPolicy:'no-referrer', signal:AbortSignal.timeout(1800)
    });
    if(!res.ok || Number(res.headers.get('Content-Length'))>4096) return 0;
    const data=await res.json();
    if(data?.status==='ok' && valid(data.proxyPort)) return data.proxyPort;
  }catch{}
  return 0;
}
function activePort(state,host){
  const one=state.value?.rules?.singleProxy;
  return owned(state) && state.value?.mode==='fixed_servers' &&
    one?.scheme==='socks5' && one.host===host ? one.port : 0;
}
async function configure(host,port){
  const before=await read(proxy);
  if(!editable(before)) throw new Error('conflict');
  const prepared=[];
  try {
    for(const [setting,val] of privacy){
      const st=await read(setting);
      if(!editable(st)){
        if(st.value!==val)throw new Error('privacy');
        continue;
      }
      if(owned(st) && st.value===val)continue;
      await write(setting,val);
      if(!owned(st))prepared.push(setting);
      if((await read(setting)).value!==val)throw new Error('privacy');
    }
    if(activePort(before,host)!==port){
      await write(proxy, {mode:'fixed_servers',rules:{
        singleProxy:{scheme:'socks5',host,port},
        bypassList:['192.168.1.1']
      }});
    }
    if(activePort(await read(proxy),host)!==port) throw new Error('conflict');
  }catch(err){
    if(!owned(before))await clear(proxy).catch(()=>{});
    for(const setting of prepared)await clear(setting).catch(()=>{});
    throw err;
  }
}
async function disable(){
  await clear(proxy);
  for(const [setting] of privacy)await clear(setting);
}
async function badge(state){
  const issue=state.warning && (state.on || state.locked);
  await chrome.action.setBadgeBackgroundColor({color:issue?'#FFC176':'#40E4C0'});
  await chrome.action.setBadgeTextColor({color:'#09242A'});
  await chrome.action.setBadgeText({text:issue?'!':state.on?'VPN':''});
  await chrome.action.setTitle({title:'Game Hub · '+(issue?'Проверь прокси':state.on?(state.source==='router'?'Через OpenWrt':'Через Amnezia'):'Обычный режим')});
}
async function run(msg){
  const saved=await chrome.storage.local.get(['enabled','manual','source']);
  // Existing app-only profiles keep their route when upgraded in place.
  let source=saved.source || (saved.enabled!==undefined || saved.manual!==undefined ? 'app' : 'router');
  const old=await read(proxy);
  let on=!!saved.enabled;
  let manual=valid(saved.manual)?saved.manual:0;
  let warning='';
  let port=0;
  try {
    if(msg.op==='source'){
      if(on || owned(old) || !['router','app'].includes(msg.value))throw new Error('source');
      source=msg.value;
      await chrome.storage.local.set({source});
    }
    if(msg.op==='set' && msg.enabled===false){
      await disable();
      on=false;
      await chrome.storage.local.set({enabled:false,source});
    }else{
      if(msg.op==='port' && source==='app'){
        if(msg.value!==0 && !valid(msg.value))throw new Error('port');
        manual=msg.value;
        await chrome.storage.local.set({manual});
      }
      const start=msg.op==='set' && msg.enabled===true;
      if(source==='router'){
        port=ROUTER_PORT;
      }else if(on || start || ['status','port','source'].includes(msg.op)){
        port=manual || await discover();
      }
      if(on || start){
        if(!port && !on)throw new Error('offline');
        // If a previously enabled profile loses Amnezia, keep a fixed proxy.
        // Port 1 is reserved. Never provide a DIRECT fallback.
        await configure(source==='router'?ROUTER:LOCAL,port || 1);
        if(!on)await chrome.storage.local.set({enabled:true,source});
        on=true;
        if(!port)warning='offline';
      }else if(owned(old)){
        await disable();
      }
    }
  }catch(e){
    warning=['offline','conflict','privacy','port','source'].includes(e.message)?e.message:'setting';
  }
  const now=await read(proxy);
  const locked=!editable(now);
  if(locked)warning='conflict';
  if(on && !warning && (!port || activePort(now,source==='router'?ROUTER:LOCAL)!==port))warning='setting';
  const state={on:on || owned(now),source,manual,port,locked,warning};
  if(on && source==='app' && !manual){
    if(!await chrome.alarms.get(WATCH))await chrome.alarms.create(WATCH,{periodInMinutes:0.5});
  }else if(await chrome.alarms.get(WATCH)){
    await chrome.alarms.clear(WATCH);
  }
  await badge(state);
  return state;
}
let tail=Promise.resolve();
function queue(msg){
  tail=tail.then(()=>run(msg)).catch(()=>({warning:'setting',locked:true}));
  return tail;
}
function sync(){queue({op:'sync'});}
chrome.runtime.onInstalled.addListener(sync);
chrome.runtime.onStartup.addListener(sync);
chrome.alarms.onAlarm.addListener(a=>{if(a.name===WATCH)sync();});
proxy.onChange.addListener(sync);
chrome.runtime.onMessage.addListener((msg,sender,send)=>{
  if(sender.id!==chrome.runtime.id || !['status','set','port','source'].includes(msg?.op))return;
  queue(msg).then(send);
  return true;
});
