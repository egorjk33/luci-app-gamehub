'use strict';
const el=id=>document.getElementById(id);
const button=el('switch');
const problems={
  source:'Чтобы сменить источник, сначала выключи VPN в этом профиле.',
  conflict:'Отключи старое расширение Game Hub VPN и другие прокси в этом профиле. Проверь политики Chrome.',
  privacy:'Не удалось настроить WebRTC или предзагрузку. Проверь расширения приватности.',
  port:'Введи порт от 1024 до 65535 из приложения. Порт 49490 служебный.',
  setting:'Chrome не применил настройки. Открой панель ещё раз.',
  offline:'В AmneziaVPN выбери страну Premium и включи «Локальный прокси» в настройках локации.'
};
let enabled=false;
async function request(msg){
  for(const id of ['switch','router','app'])el(id).disabled=true;
  const state=await chrome.runtime.sendMessage(msg).catch(()=>null)||{locked:true,warning:'setting'};
  const {on,locked,port,manual,warning}=state;
  const router=state.source==='router';
  for(const id of ['router','app']){
    const selected=state.source===id;
    el(id).setAttribute('aria-pressed',String(selected));
    el(id).disabled=selected || !!on || !!locked;
    el(id).title=on && !selected?'Для смены источника выключи VPN в этом профиле':'';
  }
  el('endpoint').hidden=!router;
  el('geo').hidden=!router;
  if(router)loadGeo();
  else { ++sequence; clearTimeout(timer); }
  document.querySelector('details').hidden=router;
  el('help').href=router?'http://192.168.1.1/cgi-bin/luci/admin/services/gamehub':'https://docs.amnezia.org/ru/documentation/instructions/local-proxy';
  el('help').querySelector('span').textContent=router?'Открыть Game Hub':'Как включить';
  enabled=!!on;
  const ok=on && !warning;
  document.body.classList.toggle('on',!!ok);
  document.body.classList.toggle('warn',!!warning);
  button.setAttribute('aria-checked',String(enabled));
  button.title=enabled?'Вернуть обычные настройки':'Включить VPN для этого профиля';
  button.disabled=!!locked && !enabled;
  el('status').textContent=locked?'Прокси занят':ok?(router?'Через роутер':'Через Amnezia'):on?'Нет связи':warning==='offline'?'Прокси выключен':'Обычный режим';
  el('route').textContent=ok?(router?'OpenWrt':'Amnezia Premium'):on?'Проверь прокси':'Без Game Hub';
  el('subtitle').textContent=ok?'Прокси выбран для обычных окон этого профиля. Страна задаётся в AmneziaVPN.':
    on?'Режим включён. Проверь локальный прокси или выключи переключатель.':
    'Переключатель меняет маршрут только в этом профиле Chrome.';
  if(router)el('subtitle').textContent=ok?
    'Этот профиль использует VPN роутера. AmneziaVPN на ПК можно закрыть.':
    'Переключатель меняет маршрут только в этом профиле Chrome.';
  el('error').textContent=problems[warning]||(!router && !on && !port && msg.op==='status'?problems.offline:'');
  el('error').hidden=!el('error').textContent;
  el('port').textContent=(manual?'Вручную':'Авто')+((port||manual)?' · '+(port||manual):'');
  el('number').value=manual||port||'';
  if(msg.op==='port' && !warning)document.querySelector('details').open=false;
}
for(const id of ['router','app'])el(id).addEventListener('click',()=>request({op:'source',value:id}));
button.addEventListener('click',()=>request({op:'set',enabled:!enabled}));
el('auto').addEventListener('click',()=>request({op:'port',value:0}));
el('form').addEventListener('submit',e=>{
  e.preventDefault();
  request({op:'port',value:el('number').valueAsNumber});
});

// Runs only in the top frame of a Game Hub tab in this Chrome profile.
// Use LuCI's own RPC transport and permissions. No session ID leaves the page.
async function countryRpc(target,expected,expectedSSID){
  const home='/cgi-bin/luci/admin/services/gamehub';
  if(!['https://192.168.1.1','http://192.168.1.1'].includes(location.origin) ||
     location.pathname.replace(/\/$/,'')!==home || self!==top ||
     !window.L?.require || !document.querySelector('#gh'))return {error:'login'};
  try{
    const rpc=await window.L.require('rpc');
    const call=(method,params=[])=>rpc.declare({object:'gamehubwifi',method,params,reject:true,nobatch:true});
    const scope=await call('scope')();
    if(scope?.result!=='ok'||typeof scope.ssid!=='string'||!scope.ssid.trim()||
       (target && scope.ssid!==expectedSSID))return {error:'scope'};
    const d=await call('premium')();
    if(typeof d?.linked!=='boolean')return {error:'panel'};
    if(!d.linked)return {error:'key'};
    const codes=[...new Set((d.list||[]).filter(l=>l?.proto&&/^[A-Z]{2}$/.test(l.code)).map(l=>l.code))];
    const active=/^[A-Z]{2}$/.test(d.active)?d.active:'';
    const readonly=window.L.hasViewPermission?.()===false;
    if(target){
      if(readonly)return {error:'acl'};
      if(d.busy)return {error:'busy'};
      if(!codes.includes(target)||expected!==active||target===active)return {error:'changed'};
      const reply=await call('manage',['ssid','op','country','key'])(scope.ssid,'select',target,'');
      return reply?.result==='ok'?{accepted:true}:{error:reply?.result==='busy'?'busy':'rejected'};
    }
    return {codes,active,ssid:scope.ssid,connected:!!d.connected,busy:!!d.busy,readonly,
      result:['selected','reverted','restore','failed','gateway','activate'].includes(d.result)?d.result:''};
  }catch{return {error:'login'};}
}
const path='/cgi-bin/luci/admin/services/gamehub';
const homes=['https://192.168.1.1','http://192.168.1.1'].map(x=>x+path);
const hints={
  login:'Открой Game Hub в этом профиле, войди в LuCI и снова открой расширение.',
  scope:'Проверь привязку VPN-сети в Game Hub.',
  panel:'Для выбора страны нужен модуль Premium в Game Hub.',
  key:'Сначала добавь подписку Premium в Game Hub.',
  acl:'У этой сессии LuCI нет прав для смены страны.',
  changed:'Настройки изменились. Обнови список и выбери страну заново.',
  busy:'Роутер занят. Обнови состояние через несколько секунд.',
  rejected:'Роутер не принял запрос. Проверь панель Premium в Game Hub.',
  empty:'Нет доступных стран AmneziaWG. Обнови список в Game Hub.',
  unknown:'Результат пока неизвестен. Проверь страну в Game Hub.'
};
let sequence=0, timer, view=null, waiting='', until=0;
const select=el('country'), apply=el('apply');
const validCode=c=>typeof c==='string' && /^[A-Z]{2}$/.test(c);
function note(text,issue=false){
  el('result').textContent=text;
  el('result').classList.toggle('issue',issue);
}
function nameOf(c){
  try{return new Intl.DisplayNames(['ru'],{type:'region'}).of(c)||c;}catch{return c;}
}
function lockGeo(){
  apply.disabled=select.disabled||!view||!view.codes.includes(select.value)||select.value===view.active;
}
async function inPanel(target,previous){
  const tabs=(await chrome.tabs.query({url:homes.map(x=>x+'*')})).filter(t=>{
    if(t.incognito||t.discarded||!t.url)return false;
    const u=new URL(t.url);
    return homes.includes(u.origin+u.pathname.replace(/\/$/,''));
  }).sort((a,b)=>Number(b.url.startsWith('https:'))-Number(a.url.startsWith('https:')));
  // Pin writes to the exact document that provided the displayed country list.
  if(previous&&!tabs.some(t=>t.id===previous.tab))return {error:'login'};
  for(const tab of tabs){
    if(previous&&tab.id!==previous.tab)continue;
    const where=previous?{tabId:tab.id,documentIds:[previous.doc]}:{tabId:tab.id,frameIds:[0]};
    const [r]=await chrome.scripting.executeScript({target:where,world:'MAIN',func:countryRpc,args:[target,previous?.active||'',previous?.ssid||'']});
    if(!r?.result||r.result.error==='login')continue;
    return {...r.result,tab:tab.id,doc:r.documentId};
  }
  return {error:'login'};
}
async function loadGeo(target=''){
  const token=++sequence, previous=target?view:null;
  if(target&&!previous)return;
  clearTimeout(timer);
  view=null;
  select.disabled=apply.disabled=el('refresh').disabled=true;
  if(!waiting)note(target?'Запрашиваю смену страны…':'Связываюсь с Game Hub…');
  let d;
  try{
    d=await Promise.race([inPanel(target,previous),
      new Promise(done=>setTimeout(()=>done({error:target?'unknown':'login'}),10000))]);
  }catch{d={error:target?'unknown':'login'};}
  if(token!==sequence)return;
  el('refresh').disabled=false;
  const later=()=>{timer=setTimeout(()=>loadGeo(),1700);};
  if(target&&d.accepted===true){
    waiting=target; until=Date.now()+120000;
    note('Подключаю · '+nameOf(target)+'…');
    later();return;
  }
  if(d.error||!Array.isArray(d.codes)){
    el('locations').hidden=true;
    note(hints[d.error]||hints.unknown,true);
    return;
  }
  const codes=d.codes.filter(validCode).slice(0,250);
  const active=validCode(d.active)?d.active:'';
  if(!codes.length){el('locations').hidden=true;note(hints.empty,true);return;}
  el('locations').hidden=false;
  const names=codes.map(c=>[c,nameOf(c)]).sort((a,b)=>a[1].localeCompare(b[1],'ru'));
  select.replaceChildren(...names.map(([c,n])=>new Option(n+' · '+c,c)));
  if(!codes.includes(active))select.add(new Option('Выбери страну',''),0);
  select.value=codes.includes(waiting)?waiting:codes.includes(active)?active:'';
  view={codes,active,ssid:d.ssid,tab:d.tab,doc:d.doc};
  if(d.busy || waiting&&active!==waiting&&Date.now()>until-115000){
    note(waiting?'Подключаю · '+nameOf(waiting)+'…':'Роутер обновляет VPN…');
    if(!waiting||Date.now()<until)later();
    else {waiting='';note(hints.unknown,true);}
    return;
  }
  select.disabled=!!d.readonly;
  lockGeo();
  const current=active?nameOf(active):'Страна не выбрана';
  if(d.readonly)note(hints.acl,true);
  else if(waiting&&active!==waiting)note(d.result==='reverted'?'Откат · '+current:'Смена не подтверждена. Сейчас · '+current,true);
  else if(active)note(current+(d.connected?' · VPN отвечает':' · нет свежего соединения'),!d.connected);
  else note(current);
  waiting='';
}
select.addEventListener('change',lockGeo);
el('refresh').addEventListener('click',()=>loadGeo());
apply.addEventListener('click',()=>{
  if(!apply.disabled&&view&&validCode(select.value))loadGeo(select.value);
});
request({op:'status'});
