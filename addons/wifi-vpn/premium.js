      // The subscription key is never read back into LuCI.
      var premium=rpc.declare({object:'gamehubwifi',method:'premium',reject:true});
      var manage=rpc.declare({object:'gamehubwifi',method:'manage',params:['ssid','op','country','key'],reject:true,nobatch:true});
      var sub=document.createElement('div');
      sub.className='amz';
      sub.innerHTML=`
<style>
#gh .amz{margin:16px 0 12px;padding:15px 16px;border:1px solid var(--border);background:var(--soft);border-radius:12px}
#gh .amz .amz-grid{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin:12px 0}
#gh .amz .amz-line{display:flex;gap:8px;align-items:center}
#gh .amz label{display:block;color:var(--muted);font-size:12px;margin:0 0 5px}
#gh .amz select,#gh .amz input{min-width:0;max-width:none;flex:1;margin:0;width:100%;border:1px solid var(--border);background:var(--bg);color:var(--ink);border-radius:8px;padding:0 7px;font:14px system-ui;height:39px}
#gh .amz select{appearance:auto}
#gh .amz button{margin:0;font:600 13px system-ui;height:39px;padding:0 12px}
#gh .amz .link{color:var(--textmint);height:auto;padding:3px;background:transparent}
#gh .amz .link:hover{text-decoration:underline}
#gh .amz details{margin:10px 0 0;border-top:1px solid var(--border);padding-top:10px}
#gh .amz summary{cursor:pointer;color:var(--textmint);font-size:13px;font-weight:600}
#gh .amz .amz-keyline{margin:12px 0 5px}
#gh .amz .amz-now{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
#gh .amz .amz-actions{display:flex;gap:12px;flex-wrap:wrap}
#gh .amz .gh-tag{background:var(--bg)}
#gh .amz .gh-tag.gh-on{color:#046447;background:#d7f8e9}
#gh .amz .amz-text{margin-top:7px;line-height:1.55;display:block;font-size:12px;overflow-wrap:anywhere;color:var(--muted)}
#gh .amz .warn{color:var(--hot)}
#gh .gh-vpn .file-caption{display:block;margin-bottom:-7px}
@media(max-width:850px){#gh .amz .amz-grid{grid-template-columns:minmax(0,1fr)}}
@media(max-width:460px){#gh .amz{padding:10px}#gh .amz .amz-line{flex-wrap:wrap}#gh .amz select{flex:1 0 100%}#gh .amz .amz-line button{width:100%}#gh .amz .amz-actions{gap:7px}}
</style>
<div class="gh-row"><div class="amz-now"><b>Amnezia Premium</b><span class="gh-tag" data-a="state">Загрузка…</span></div><small data-a="live"></small></div>
<div data-a="countries" hidden>
  <div class="amz-grid">
    <div><label for="gh-country">Страна подключения</label>
      <div class="amz-line"><select id="gh-country" data-a="choice"></select><button type="button" data-a="select">Подключить</button></div></div>
    <div><label for="gh-alt">Резервная страна</label>
      <div class="amz-line"><select id="gh-alt" data-a="alt"></select><button type="button" class="gh-pick" data-a="backup">Сохранить</button></div></div>
  </div>
  <div class="gh-row"><small data-a="synced"></small><div class="amz-actions">
    <button class="link" data-a="sync" type="button">Обновить страны</button>
    <button class="link" data-a="ping" type="button">Измерить пинг</button></div></div>
  <div data-a="autoinfo" class="amz-text"></div>
</div>
<details data-a="keys">
  <summary data-a="caption">Добавить подписку</summary>
  <div class="amz-line amz-keyline" data-a="keyline">
    <input type="password" placeholder="vpn://…" data-a="key" aria-label="Ключ подписки" maxlength="16384" autocomplete="off" spellcheck="false">
    <button type="button" data-a="link">Загрузить страны</button>
  </div>
  <div class="gh-row"><small class="amz-text" data-a="help"></small>
    <button class="link" data-a="forget" type="button" hidden>Удалить ключ</button></div>
</details>
<div data-a="notice" role="status" aria-live="polite" class="amz-text"></div>`;
      panel.insertBefore(sub,q('.gh-filebar'));
      var fileCaption=document.createElement('small');fileCaption.className='file-caption';
      fileCaption.textContent='Ручная замена профиля';panel.insertBefore(fileCaption,q('.gh-filebar'));
      var a=function(key){return sub.querySelector('[data-a="'+key+'"]');};
      var last=null, sent=false, timer, signature='', fetching=false, awaiting='', first=true;
      var https=location.protocol==='https:';
      a('keyline').hidden=!https;
      a('help').textContent=https?'Роутер сохранит ключ для запросов к Amnezia. Выбери страну после загрузки списка.':'Открой LuCI по HTTPS для ввода ключа или передай его установщиком через SSH.';
      var notes={
        linked:'Список загружен. Выбери страну и нажми «Подключить».',
        selected:'Страна изменена. VPN-сервер ответил.',settings:'Настройки резерва сохранены.',
        synced:'Список стран обновлён.',renewed:'Профиль обновлён.',failover:'Подключена резервная страна.',
        offline:'Ответа от VPN нет.',probe:'Проверка завершена.',forgotten:'Ключ удалён. Текущий профиль оставлен на роутере.',
        key:'Нужен ключ vpn:// от Amnezia Premium.',auth:'Amnezia не приняла ключ или сессию. Проверь этот ключ в официальном приложении.',
        forbidden:'Amnezia отклонила запрос (403). Срок подписки и действительность ключа не подтверждены.',
        denied:'Шлюз отказал в доступе. Подтверждённого ответа API нет. Проверь подключение в Amnezia.',
        request:'Сервер не распознал запрос. Проверь версию клиента и доступность API.',
        signin:'Amnezia требует вход по электронной почте. Открой официальное приложение.',
        captcha:'Amnezia требует подтверждение. Пройди проверку в официальном приложении.',
        inactive:'Сервис не подтвердил активацию подписки. Проверь её в личном кабинете.',
        expired:'Сервис сообщил об истечении подписки. Проверь срок действия в Amnezia.',
        limit:'Сервис сообщил о конфликте или лимите конфигураций. Проверь устройства в Amnezia.',
        gateway:'Основной и резервные шлюзы Amnezia не ответили. Текущий профиль сохранён.',
        directory:'Не удалось получить список резервных шлюзов Amnezia. Проверь DNS и время роутера.',
        transport:'Не удалось подготовить защищённый запрос. Проверь установку модуля.',
        devices:'Достигнут лимит устройств. Проверь список устройств в Amnezia.',
        api:'Сервис Amnezia отклонил запрос. Проверь код ответа ниже.',
        missing:'Метод API Amnezia недоступен.',upgrade:'Amnezia требует обновить клиент.',
        response:'Шлюз вернул неподдерживаемый ответ.',limited:'Amnezia ограничила запросы. Повтори позже.',
        countries:'Сервис не вернул список стран.',country:'Выбери доступную страну с поддержкой AmneziaWG.',
        driver:'Не удалось получить ключ устройства AmneziaWG.',profile:'Профиль страны несовместим с этим драйвером.',
        reverted:'VPN не ответил. Предыдущий профиль восстановлен.',restore:'Не удалось подтвердить восстановление. Проверь интерфейс pzawg.',
        activate:'Не удалось применить профиль. Проверь pzawg, правила сети и отложенные изменения LuCI.',
        write:'Не удалось записать настройки на роутер.',scope:errors.scope,busy:errors.busy,
        failed:errors.failed,invalid:'Проверь формат ключа и страну.',lost:errors.lost
      };
      function message(k){
        a('notice').textContent=notes[k]||'';
        a('notice').classList.toggle('warn',!!k&&!['linked','selected','synced','renewed','probe','forgotten','settings','failover'].includes(k));
      }
      function country(l){
        var name=l.name||l.code;
        try{name=new Intl.DisplayNames(['ru'],{type:'region'}).of(l.code)||name;}catch(e){}
        return name+' · '+l.code;
      }
      function lock(){
        var block=sent||!net||!last||last.busy||busy||L.hasViewPermission()===false;
        sub.querySelectorAll('button,select,input').forEach(function(e){e.disabled=!!block;});
        a('select').disabled=block||!a('choice').value;
        a('alt').disabled=a('backup').disabled=block||!last.active;
        if(last&&last.busy||sent){pick.disabled=save.disabled=undo.disabled=true;}
      }
      function show(d){
        if(typeof d.linked!=='boolean'){message('lost');return;}
        var changed=last && !d.busy && (last.busy||last.active!==d.active);
        last=d;
        if(changed)find();
        var list=d.list||[],items=list.filter(function(l){return l.proto;});
        a('caption').textContent=d.linked?'Управление ключом':'Добавить подписку';
        a('forget').hidden=!d.linked;
        if(first||awaiting==='link'&&!d.busy||awaiting==='forget'&&!d.busy)a('keys').open=!d.linked;
        first=false;
        a('countries').hidden=!d.linked;
        a('state').textContent=d.busy?'Выполняется…':!d.linked?'Нет ключа':d.active||'Страна не выбрана';
        a('state').classList.toggle('gh-on',!!(d.active&&d.connected));
        var age=Date.now()/1000-d.probed;
        a('live').title='Пинг до 1.1.1.1 через активный VPN. Статус по времени последнего рукопожатия AmneziaWG.';
        a('live').textContent=(d.connected?'VPN отвечает':'Нет свежего соединения')+(d.ping&&age>=0&&age<900?' · '+String(d.ping).replace('.',',')+' мс':'');
        var sig=JSON.stringify([list,d.active,d.backup]);
        if(sig!==signature){
          signature=sig;
          var current=a('choice').value;
          a('choice').replaceChildren();a('alt').replaceChildren(new Option('Отключена',''));
          list.forEach(function(l){
            var o=new Option(country(l)+(l.proto?'':' · без AWG'),l.code);o.disabled=!l.proto;a('choice').add(o);
            if(l.proto&&l.code!==d.active)a('alt').add(new Option(country(l),l.code));
          });
          var pref=[d.active,current,'DE'].find(function(v){return items.some(function(l){return l.code===v;});});
          a('choice').value=pref||(items[0]&&items[0].code)||'';
          a('alt').value=d.backup||'';
        }
        a('synced').textContent='Стран с AWG '+items.length+' из '+list.length+(d.synced?' · '+new Date(d.synced*1000).toLocaleDateString('ru-RU'):'');
        a('autoinfo').textContent=d.backup?'Резерв '+d.backup+' включится после двух неудачных проверок с интервалом 3 минуты.':'Автопереход выключен. Страны и выбранный профиль обновляются раз в неделю.';
        if(d.busy)a('notice').textContent='Подожди, пока роутер завершит операцию.';
        else{
          message(d.result);awaiting='';
          if(d.detail&&a('notice').classList.contains('warn')){
            var detail=document.createElement('small');detail.style.display='block';
            detail.textContent=d.detail;a('notice').appendChild(detail);
          }
        }
        paint();lock();
      }
      function again(ms){clearTimeout(timer);timer=setTimeout(refreshPremium,ms);}
      function refreshPremium(){
        if(!first&&!panel.isConnected)return;
        if(fetching||sent){again(1800);return;}
        fetching=true;
        premium().then(function(d){if(!sent&&d)show(d);}).catch(function(){message('lost');})
          .finally(function(){fetching=false;again(last&&last.busy?1800:30000);});
      }
      async function doAction(op){
        if(!net||sent||!last||last.busy)return;
        if(op==='forget'&&!window.confirm('Удалить ключ подписки и отключить обновления? Текущий профиль VPN останется на роутере.'))return;
        var value=op==='select'?a('choice').value:op==='backup'?a('alt').value:'';
        var secret=op==='link'?a('key').value.trim():'';
        if(op==='link'&&(!https||!secret.startsWith('vpn://'))){message('key');return;}
        a('key').value='';sent=true;lock();
        try{
          var r=await manage(net.ssid,op,value,secret);
          if(!r||r.result!=='ok'){message((r&&r.result)||'failed');return;}
          awaiting=op;last.busy=true;show(last);again(600);
        }catch(e){message('lost');}
        finally{secret='';sent=false;paint();lock();}
      }
      ['link','sync','select','backup','ping','forget'].forEach(function(k){a(k).onclick=function(){doAction(k);};});
      refreshPremium();
