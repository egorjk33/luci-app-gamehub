// SPDX-License-Identifier: GPL-3.0-only
'use strict';
// Keep one local preference per profile. No sync, cookies, or tab access.
const ROUTER = '192.168.1.1';
const PORT = 17891;
const SCOPE = 'regular_only';
const SETTINGS = {
  mode: 'fixed_servers',
  rules: {
    singleProxy: { scheme: 'socks5', host: ROUTER, port: PORT },
    bypassList: [ROUTER]
  }
};
const proxy = chrome.proxy.settings;
const owned = s => s.levelOfControl === 'controlled_by_this_extension';
const adjustable = s => owned(s) || s.levelOfControl === 'controllable_by_this_extension';
const privacy = [
  [chrome.privacy.network.webRTCIPHandlingPolicy,'disable_non_proxied_udp'],
  [chrome.privacy.network.networkPredictionEnabled,false]
].filter(([setting])=>!!setting);
function call(setting, action, arg){
  return new Promise((resolve,reject)=>{
    setting[action](arg,value=>{
      if(chrome.runtime.lastError)reject(new Error('setting'));
      else resolve(value);
    });
  });
}
const read = setting => call(setting,'get',{incognito:false});
const write = (setting,value) => call(setting,'set',{scope:SCOPE,value});
const clear = setting => call(setting,'clear',{scope:SCOPE});
function correct(config){
  const one=config.value?.rules?.singleProxy;
  return owned(config) && config.value?.mode==='fixed_servers' &&
    one?.scheme==='socks5' && one.host===ROUTER && one.port===PORT;
}
async function inspect(){
  const cfg=await read(proxy);
  const on=correct(cfg);
  let warning='';
  if (!adjustable(cfg)) warning='other';
  else if (!on && (owned(cfg) || (await chrome.storage.local.get('enabled')).enabled)) warning='changed';
  if(on){
    for(const [setting,value] of privacy){
      if((await read(setting)).value!==value)warning='protection';
    }
  }
  return {on,managed:owned(cfg),locked:!adjustable(cfg),warning};
}
async function badge(state){
  const label=state.warning?'!':state.on?'VPN':'';
  const action=chrome.action;
  await action.setBadgeBackgroundColor({color:state.warning?'#FFC176':'#40E4C0'});
  if(action.setBadgeTextColor)await action.setBadgeTextColor({color:'#09242A'});
  await action.setBadgeText({text:label});
  await action.setTitle({title:'Game Hub · '+(state.warning?'Проверь настройки':state.on?'VPN включён':'VPN выключен')});
}
async function releasePrivacy(){
  for (const [setting] of privacy) await clear(setting);
}
async function toggle(enable){
  const before=await read(proxy);
  if(!enable){
    await clear(proxy);
    await releasePrivacy();
    return;
  }
  if(!adjustable(before))throw new Error('other');
  const prepared=[];
  try {
    for(const [setting,value] of privacy){
      const status=await read(setting);
      if(!adjustable(status)){
        if(status.value!==value)throw new Error('privacy');
        continue;
      }
      await write(setting,value);
      if(!owned(status))prepared.push(setting);
      if((await read(setting)).value!==value)throw new Error('privacy');
    }
    await write(proxy,SETTINGS);
    if(!correct(await read(proxy)))throw new Error('other');
  }catch(err){
    if(!owned(before))await clear(proxy).catch(()=>{});
    for(const setting of prepared)await clear(setting).catch(()=>{});
    throw err;
  }
}
let tail=Promise.resolve();
function queue(fn){
  const task=tail.then(fn,fn);
  tail=task.catch(()=>{});
  return task;
}
async function update(){
  const state=await inspect();
  await badge(state);
  return state;
}
function repaint(){queue(update);}
// Some builds reset proxy overrides when an unpacked extension reloads.
function restore(){
  queue(async()=>{
    const saved=await chrome.storage.local.get('enabled');
    const status=await inspect();
    if(saved.enabled===true && !status.locked && (!status.on || status.warning)){
      await toggle(true).catch(()=>{});
    }else if(saved.enabled===false && status.managed){
      await toggle(false).catch(()=>{});
    }
    await update();
  });
}
chrome.runtime.onInstalled.addListener(restore);
chrome.runtime.onStartup.addListener(restore);
restore();
proxy.onChange.addListener(repaint);
for(const [setting] of privacy)setting.onChange.addListener(repaint);
chrome.runtime.onMessage.addListener((msg,sender,send)=>{
  if(sender.id!==chrome.runtime.id || !['status','set'].includes(msg?.op))return;
  queue(async()=>{
    let error='';
    try{
      if(msg.op==='set'&&typeof msg.enabled==='boolean'){
        await toggle(msg.enabled);
        await chrome.storage.local.set({enabled:msg.enabled});
      }
    }catch(e){error=['privacy','other'].includes(e.message)?e.message:'setting';}
    return {...await update(),error};
  }).then(send,()=>send({locked:true,error:'setting'}));
  return true;
});
