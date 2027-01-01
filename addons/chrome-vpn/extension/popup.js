'use strict';
const byId=id=>document.getElementById(id);
const button=byId('switch');
const errors={
  other:'Прокси контролирует другое расширение или политика Chrome. Проверь настройки профиля.',
  changed:'Прокси не применился. Включи VPN ещё раз и проверь IP.',
  privacy:'Не удалось включить защиту WebRTC. Проверь политики Chrome и другие расширения.',
  protection:'Параметры WebRTC или предзагрузки изменены. Проверь настройки конфиденциальности.',
  setting:'Chrome не применил настройки. Закрой и заново открой панель.'
};
let enabled=false;
async function request(msg){
  button.disabled=true;
  const state=await chrome.runtime.sendMessage(msg).catch(()=>null)||{locked:true,error:'setting'};
  const on=!!state.on;
  enabled=!!state.managed;
  document.body.classList.toggle('on',on);
  button.setAttribute('aria-checked',String(enabled));
  button.title=enabled?'Выключить VPN':'Включить VPN';
  button.disabled=!!state.locked;
  byId('status').textContent=state.locked?'Нет управления':on?'VPN включён':enabled?'Проверь VPN':'VPN выключен';
  byId('route').textContent=state.locked?'Настройки Chrome':on?'OpenWrt':'Обычный режим';
  byId('subtitle').textContent=on?'Выбран VPN роутера. Страна общая с выделенной сетью Wi-Fi.':'Действуют обычные настройки Chrome. Переключатель меняет только этот профиль.';
  byId('error').textContent=errors[state.error||state.warning]||'';
  byId('error').hidden=!byId('error').textContent;
}
button.addEventListener('click',()=>request({op:'set',enabled:!enabled}));
request({op:'status'});
