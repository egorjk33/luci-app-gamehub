    // Game Hub Wi-Fi VPN add-on. The router handles Premium API requests.
    (function () {
      var scope = rpc.declare({object:'gamehubwifi',method:'scope',reject:true});
      var apply = rpc.declare({object:'gamehubwifi',method:'replace',params:['ssid','config'],reject:true,nobatch:true});
      var restore = rpc.declare({object:'gamehubwifi',method:'undo',params:['ssid'],reject:true,nobatch:true});
      var panel=document.createElement('section');
      panel.className='gh-panel gh-vpn';
      panel.setAttribute('aria-label','VPN для Wi-Fi');
      panel.innerHTML=`
<style>
#gh .gh-vpn{grid-column:1/-1}
#gh .gh-vpn .gh-net-label{display:flex;align-items:center;gap:8px;max-width:100%;overflow-wrap:anywhere}
#gh .gh-vpn .gh-net-label svg{color:var(--textmint);flex:none}
#gh .gh-vpn .gh-filebar{display:flex;align-items:center;gap:10px;margin:15px 0 11px}
#gh .gh-vpn .gh-filebox{flex:1;display:flex;align-items:center;gap:12px;padding:5px 6px;border:1px solid var(--border);border-radius:11px;background:var(--soft);min-width:0}
#gh .gh-vpn button{width:auto;margin:0;padding:0 16px;flex-shrink:0;height:46px;font-size:13px}
#gh .gh-vpn button.gh-pick{background:var(--bg);color:var(--ink);border:1px solid var(--border);height:34px;padding:0 12px;border-radius:7px}
#gh .gh-vpn button.gh-undo{padding:0;background:transparent;color:var(--textmint);height:auto;font-weight:600;font-size:12px}
#gh .gh-vpn button.gh-undo:hover{text-decoration:underline}
#gh .gh-vpn .gh-filebox span{white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:13px;color:var(--muted)}
#gh .gh-vpn .gh-filebox .picked{font-weight:600;color:var(--ink)}
#gh .gh-vpn .gh-row>small{flex:1 1 270px}
#gh .gh-vpn .gh-vpn-note{font-size:13px;font-weight:600;margin:9px 0 0;color:var(--textmint)}
#gh .gh-vpn .gh-vpn-note:empty{display:none}
#gh .gh-vpn .gh-vpn-note.warn{color:var(--hot)}
@media(max-width:590px){#gh .gh-vpn .gh-filebar{display:grid;grid-template-columns:minmax(0,1fr)}#gh .gh-vpn .gh-filebox{gap:7px}#gh .gh-vpn button.gh-pick{padding:0 9px}#gh .gh-vpn .gh-row{gap:8px}}
</style>
<div class="gh-row">
  <div class="gh-head">VPN для Wi-Fi</div>
  <div class="gh-tag gh-net-label"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M2 8q10-9 20 0M5.5 12q6.5-6 13 0M9 16q3-3 6 0"/><circle cx="12" cy="20" r="1" fill="currentColor"/></svg><span data-vpn="ssid">AmneziaWG</span></div>
</div>
<div class="gh-filebar">
  <div class="gh-filebox">
    <input type="file" accept=".conf" hidden aria-label="Конфигурация AmneziaWG">
    <button class="gh-pick" type="button" disabled>Выбрать .conf</button>
    <span data-vpn="name" aria-live="polite">Файл не выбран</span>
  </div>
  <button type="button" class="gh-save" disabled>Заменить профиль</button>
</div>
<div class="gh-row">
  <small>AmneziaWG · Соединение этой сети ненадолго прервётся.</small>
  <button type="button" class="gh-undo" hidden>Вернуть предыдущий профиль</button>
</div>
<small data-vpn="plain" hidden>Для передачи ключей используй HTTPS или доверенную домашнюю сеть.</small>
<div class="gh-vpn-note" role="status" aria-live="polite"></div>`;
      var grid=app.querySelector('.gh-grid'), updates=app.querySelector('[data-id="lastCheck"]');
      grid.insertBefore(panel,updates?updates.closest('section'):null);
      var q=function(x){return panel.querySelector(x);};
      var file=q('input'), name=q('[data-vpn=name]'), pick=q('.gh-pick'), save=q('.gh-save'), undo=q('.gh-undo');
      var msg=q('.gh-vpn-note'), net=null, busy=false, chosen=null;
      var errors={
        format:'Нужен файл AmneziaWG с одним сервером, IPv4 и полным маршрутом 0.0.0.0/0.',
        scope:'Нужна одна отдельная сеть Wi-Fi с уже настроенным интерфейсом pzawg.',
        busy:'Уже идёт замена профиля. Подожди немного.',
        restart:'Профиль записан. Перезапусти pzawg в разделе «Сеть → Интерфейсы».',
        failed:'Изменение не выполнено. Проверь отложенные настройки сети и совместимость профиля с драйвером.',
        lost:'Связь с LuCI прервалась. Обнови страницу перед повторной попыткой.'
      };
      function note(text,warn){msg.textContent=text;msg.classList.toggle('warn',!!warn);}
      function paint(){
        var disabled=busy||!net||L.hasViewPermission()===false;
        pick.disabled=disabled;save.disabled=disabled||!chosen;undo.disabled=disabled;
        undo.hidden=!net||!net.backup;
        if(last&&(last.busy||sent))pick.disabled=save.disabled=undo.disabled=true;
        name.textContent=chosen?chosen.name:'Файл не выбран';
        name.classList.toggle('picked',!!chosen);
        q('[data-vpn=plain]').hidden=location.protocol!=='http:'||!chosen;
        save.textContent=busy?'Сохранение…':'Заменить профиль';
      }
      function find(){
        scope().then(function(s){
          if(!s||s.result!=='ok'){note(errors.scope,true);return;}
          net=s;q('[data-vpn=ssid]').textContent=s.ssid;
          if(L.hasViewPermission()===false)note('Для замены профиля нужны права администратора.',true);
          paint();lock();
        }).catch(function(){note(errors.lost,true);});
      }
      pick.onclick=function(){file.click();};
      file.onchange=function(){
        chosen=file.files[0]||null;file.value='';
        if(chosen&&(!/\.conf$/i.test(chosen.name)||!chosen.size||chosen.size>65536)){
          chosen=null;note('Выбери файл .conf размером до 64 КиБ.',true);
        }else note('');
        paint();
      };
      async function change(back){
        if(!net||busy||(!back&&!chosen))return;
        if(back&&!window.confirm('Вернуть предыдущий профиль VPN для сети «'+net.ssid+'»?'))return;
        busy=true;paint();lock();note('');
        try{
          var reply;
          if(back)reply=await restore(net.ssid);
          else{
            var raw=await chosen.text();
            // Exclude provider comments, including any subscription links.
            var clean=raw.split(/\r\n?|\n/).map(function(l){return l.replace(/[#;].*$/,'').trim();}).filter(Boolean).join('\n');
            raw='';
            if(!/^\[Interface\]$/im.test(clean)||!/^\[Peer\]$/im.test(clean)){
              note(errors.format,true);return;
            }
            reply=await apply(net.ssid,clean);
            clean='';
          }
          if(!reply||reply.result!=='ok'){
            note(errors[reply&&reply.result]||errors.failed,true);
            if(reply&&reply.result==='scope')net=null;
            return;
          }
          note(back?'Предыдущий профиль восстановлен.':'Профиль сохранён. Интерфейс pzawg перезапускается.');
          chosen=null;net.backup=!back;
        }catch(e){note(errors.lost,true);}
        finally{busy=false;paint();lock();refreshPremium();}
      }
      save.onclick=function(){change(false);};
      undo.onclick=function(){change(true);};
      /*PREMIUM*/
      find();
    })();
