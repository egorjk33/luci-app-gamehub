'use strict';
'require view';
'require rpc';
'require poll';
'require ui';

var info=rpc.declare({object:'gamehub',method:'status',reject:true});
var start=rpc.declare({object:'gamehub',method:'start',params:['server','strategy'],reject:true});
var stop=rpc.declare({object:'gamehub',method:'stop',reject:true});
var media=rpc.declare({object:'gamehub',method:'media',params:['mode','settings'],reject:true});
var messages={
 boot:'Не удалось включить фоновый запуск. Проверь службу gamehub-gt.',
 strategy:'Выбери режим GT.',
 detect:'Автоопределение недоступно. Останови GT и попробуй ручной режим.',
 address:'Нужен публичный IPv4 и порт от 1024 до 65535. Скопируй только адрес, без пароля.',
 busy:'Сначала останови текущую сессию.',
 conflict:'Уже действует другое правило. Закрой предыдущий тест CS2 и дождись CLEAN.',
 memory:'Для запуска нужно 55 МБ свободной памяти и 30 МБ в /tmp.',
 core:'Проверь файл Tachyon и доступ к GitHub.',
 coreexit:'Ядро Tachyon завершило работу. Маршрут отключён.',
 usb:'Проверь, что хранилище Game Hub доступно.',
 route:'Не удалось установить и проверить маршрут.',
 wan:'Проверь, что обычный маршрут к этому серверу идёт через WAN.',
 listener:'Tachyon не открыл UDP-порт. Проверь, что старый тест выключен.',
 cleanup:'Проверь правило 10991 и таблицу 42724 перед новым запуском.',
 failed:'Не удалось запустить GT. Проверь состояние роутера.',
 stale:'Сессия прервалась. Перед повторным запуском проверь правила маршрутизации.'
};
var css=`
#gh{--ink:#172439;--muted:#63748b;--border:#dce4ec;--bg:#fff;--soft:#f4f7fa;--mint:#1ea988;--textmint:#067655;--hot:#b54225;color:var(--ink);font:14px/1.48 system-ui,sans-serif;max-width:1120px;margin:12px auto 28px}
#gh *{box-sizing:border-box}#gh .gh-row{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
#gh .gh-top{margin:0 0 18px}#gh .gh-id{display:flex;align-items:center;gap:12px}
#gh .gh-logo{height:44px;width:44px;display:grid;place-items:center;background:#142239;border-radius:13px;color:#67ebc8}
#gh .gh-title{font-size:23px;font-weight:720;letter-spacing:-.8px;line-height:1.15}
#gh small{font-size:12px;color:var(--muted);line-height:1.6}#gh .gh-mono{font:13px ui-monospace,Consolas,monospace}
#gh .gh-grid{display:grid;grid-template-columns:1.1fr 1fr;gap:16px}
#gh .gh-panel{border:1px solid var(--border);background:var(--bg);border-radius:16px;padding:21px;min-width:0}
#gh .gh-head{font-size:16px;font-weight:670;letter-spacing:-.25px}
#gh .gh-tag{border-radius:8px;font-size:12px;font-weight:600;background:var(--soft);color:var(--muted);padding:5px 10px}
#gh .gh-on{background:#d7f8e9;color:#046447}#gh .gh-warn{background:#ffeadc;color:#943611}
#gh .gh-route{display:flex;gap:10px;align-items:center;margin:20px 0 17px;font-size:13px}
#gh .gh-line{height:1px;flex:1;background:repeating-linear-gradient(90deg,var(--muted) 0 4px,transparent 4px 8px)}
#gh .gh-focus{font-weight:700;color:var(--textmint);letter-spacing:.1px}
#gh input{min-width:0;margin:6px 0 12px;width:100%;border:1px solid var(--border);border-radius:9px;padding:10px 12px;box-shadow:none;background:var(--soft);color:var(--ink);font:15px ui-monospace,Consolas,monospace;height:43px;max-width:none}
#gh input:focus{outline:2px solid #22bd99}#gh button{border:0;border-radius:9px;background:#0b795f;color:white;font:650 14px system-ui;cursor:pointer;width:100%;height:43px;margin:0 0 11px;box-shadow:none;text-transform:none}#gh button:hover{filter:brightness(1.12)}#gh button:disabled{opacity:.52;cursor:default}
#gh button.gh-stop{background:#9e3e28}#gh .gh-note{display:block;color:var(--muted);font-size:12px}#gh .gh-error{color:var(--hot);font-size:13px;font-weight:600;margin:0 0 7px}#gh .gh-error:empty{display:none}
#gh .gh-dark{background:#132237;border-color:#1f334c;color:#fff;display:flex;flex-direction:column}#gh .gh-dark small{color:#b4c6df}#gh .gh-speed{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:24px 0 12px}
#gh .gh-speed b{display:block;font-size:26px;letter-spacing:-1px;font-variant-numeric:tabular-nums}#gh .gh-speed span{font-size:13px;font-weight:600}
#gh .gh-trace{min-height:110px;width:100%;flex:1;position:relative;margin:6px 0 10px}#gh canvas{position:absolute;inset:0;width:100%;height:100%}
#gh .gh-stat{padding:11px 0;border-bottom:1px solid var(--border);font-size:13px}
#gh .gh-stat:last-child{border:0;padding-bottom:0}#gh .gh-stat b{font-weight:600}#gh .gh-stat span{color:var(--muted)}
#gh .gh-track{height:7px;background:var(--border);border-radius:7px;overflow:hidden;margin:13px 0 5px}#gh .gh-bar{height:100%;background:#21bb97;min-width:1px}
#gh .gh-foot{margin:14px 0;color:var(--muted);font-size:12px}
#gh .gh-strategy{display:block;color:var(--muted);font-size:12px;font-weight:600}
#gh .gh-strategy select{display:block;font:500 13px system-ui;width:100%;max-width:100%;color:var(--ink);background:var(--soft);border:1px solid var(--border);border-radius:9px;padding:10px 7px;margin:6px 0}
#gh .gh-gt-status{font-size:13px;color:var(--textmint);margin-bottom:13px}
#gh .gh-gt-rows{font-size:12px}
#gh .gh-gt-rows span:first-child{color:var(--textmint);font-weight:bold}
#gh .gh-gt-rows span:nth-child(2){font-family:monospace}
#gh [hidden]{display:none!important}
#gh .gh-modes{display:flex;gap:4px;padding:4px;border-radius:11px;background:var(--soft);margin:0 0 12px}
#gh .gh-modes button{font-size:13px;font-weight:600;background:transparent;color:var(--muted);height:34px;margin:0;border-radius:8px;flex:1}
#gh .gh-modes [aria-pressed=true]{background:var(--bg);color:var(--textmint);box-shadow:0 1px 3px #14223917;opacity:1}
#gh .gh-auto{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;margin:0 0 12px;min-height:44px;font-size:13px}
#gh .gh-auto b{font-weight:650;font-size:14px;overflow-wrap:anywhere}
#gh .gh-auto span{color:var(--muted)}
#gh [hidden]{display:none!important}
#gh .gh-media{grid-column:1/-1}
#gh .gh-duo{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px;margin:14px 0 12px}
#gh .gh-apply{display:flex;gap:8px;align-items:center;justify-content:flex-end;flex-wrap:wrap;margin:0 0 9px}
#gh .gh-apply button{height:36px;width:auto;margin:0;padding:0 15px;font-size:13px}
#gh .gh-apply .gh-secondary{background:var(--soft);color:var(--ink);border:1px solid var(--border)}
#gh .gh-apply small{margin-right:auto;line-height:1.35}
@media (max-width:560px){#gh .gh-apply small{flex:1 0 100%}#gh .gh-apply button{flex:1;padding:0 7px}}
#gh button.gh-switch{display:flex;justify-content:space-between;align-items:center;text-align:left;background:var(--soft);border:1px solid var(--border);color:var(--ink);height:auto;padding:12px 15px;margin:0;font:14px/1.35 system-ui}
#gh button.gh-switch small{display:block;font-weight:400;margin-top:3px}
#gh .gh-switch i{display:block;background:var(--muted);width:38px;height:22px;border-radius:20px;position:relative}
#gh .gh-switch i:before{content:'';position:absolute;top:3px;left:3px;background:white;width:16px;height:16px;border-radius:50%}
#gh .gh-switch[aria-checked=true]{border-color:var(--mint)}
#gh .gh-switch[aria-checked=true] i{background:#08775f}
#gh .gh-switch[aria-checked=true] i:before{left:19px}
#gh button:focus-visible{outline:2px solid var(--mint);outline-offset:3px}
@media (max-width:560px){#gh .gh-duo{grid-template-columns:1fr}}
@media (max-width:830px){#gh .gh-grid{grid-template-columns:1fr;gap:12px}#gh .gh-panel{padding:17px}#gh .gh-route{font-size:12px}}
@media (prefers-color-scheme:dark){#gh{--ink:#ecf2fa;--muted:#a1b3c9;--border:#3b4e60;--bg:#1b2b3c;--soft:#24374a;--textmint:#69e6c6;--hot:#ffae91}#gh .gh-id{background:var(--bg);padding:9px;border-radius:14px}}
#gh .gh-media label{display:block;color:var(--muted);font:500 12px/1.4 system-ui;margin:0;text-align:left;min-width:0;width:100%;padding:0}
#gh .gh-hub{align-items:center}
#gh .gh-hub .gh-switch{margin:0;min-height:64px;gap:14px;padding:12px 16px}
#gh .gh-switch i{flex-shrink:0}
#gh .gh-media input,#gh .gh-media select{min-width:0;max-width:none;width:100%;height:40px;border:1px solid var(--border);background-color:var(--soft);border-radius:8px;margin:6px 0 0;padding:5px 11px;color:var(--ink);font:550 13px system-ui}
#gh .gh-media select{padding-right:26px;cursor:pointer}
#gh .gh-media select option,#gh .gh-media select optgroup{background:var(--bg);color:var(--ink)}
#gh .gh-media :disabled{opacity:.5;cursor:default}
#gh .gh-details{border:1px solid var(--border);border-radius:10px;padding:0 15px;margin-bottom:15px}
#gh .gh-details summary{cursor:pointer;font-size:13px;font-weight:650;padding:13px 0;line-height:1.55}
#gh .gh-details summary small{float:right;font-weight:500;max-width:60%;text-align:right}
#gh .gh-details[open]{padding-bottom:14px}
#gh .gh-details[open] summary{border-bottom:1px solid var(--border)}
#gh .gh-media .gh-minor{font-size:12px;color:var(--textmint);background:transparent;padding:4px 0;width:auto;height:auto;margin:0}
#gh .gh-media .gh-minor:hover{background:transparent;text-decoration:underline}
#gh .gh-tools{gap:4px 10px;margin:8px 0 3px}
#gh .gh-components{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px;margin:14px 0}
#gh .gh-components>div{background:var(--soft);border-radius:10px;padding:11px 14px;min-width:0}
#gh .gh-components b{display:block;font:650 14px/1.45 system-ui;margin:3px 0 0}
#gh .gh-components small{overflow-wrap:anywhere;line-height:1.4}
#gh .gh-components small:empty{display:none}
#gh .gh-upbar select{width:auto;margin:0;height:36px}
#gh .gh-upbar .gh-apply{margin:0}
#gh .gh-media .gh-note{line-height:1.6;margin-top:8px}
#gh .gh-media .gh-error:empty{display:none}
#gh .gh-media [hidden]{display:none}
@media (max-width:720px){#gh .gh-components{grid-template-columns:repeat(2,minmax(0,1fr))}#gh .gh-upbar select,#gh .gh-upbar .gh-apply{width:100%}#gh .gh-upbar button{flex:1}#gh .gh-details summary small{display:block;margin:4px 0 0 13px;text-align:left;float:none;max-width:100%}}
`;
return view.extend({
 load:function(){return info();},
 render:function(initial){
    var app=E('div',{id:'gh'}), current=initial, prev=null, points=[], pending=false, req=0;
    var field=function(id){return app.querySelector('[data-id="'+id+'"]');};
    app.innerHTML=`
<style>${css}</style>
<div class="gh-row gh-top">
  <div class="gh-id"><div class="gh-logo"><svg width="29" height="29" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M4 23h6l6-14h7M13 24h7l4-9h4"/><circle cx="25" cy="8" r="2.4"/></svg></div>
  <div><div class="gh-title">Game Hub</div><small>OpenWrt · управление подключением</small></div></div>
  <div data-id="online" class="gh-tag"></div>
</div>
<div class="gh-grid">
<section class="gh-panel">
  <div class="gh-row"><div class="gh-head">CS2 / FACEIT</div><div class="gh-tag" data-id="state"></div></div>
  <div class="gh-route"><span class="gh-mono" data-id="client"></span><div class="gh-line"></div><span class="gh-focus" data-id="path"></span><div class="gh-line"></div><span>Сервер</span></div>
  <div class="gh-modes" role="group" aria-label="Выбор сервера">
    <button type="button" data-id="auto" aria-pressed="true">Авто</button>
    <button type="button" data-id="manual" aria-pressed="false">Вручную</button>
  </div>
  <label class="gh-strategy">Стратегия подключения
    <select data-id="gtStrategy">
      <option value="smart">Сначала напрямую · GT при сбое</option>
      <option value="rotate">Авторотация · GT1 → GT2 → GT3 → GT4</option>
      <option value="GT1">GT1 · фиксированный</option>
      <option value="GT2">GT2 · фиксированный</option>
      <option value="GT3">GT3 · фиксированный</option>
      <option value="GT4">GT4 · фиксированный</option>
    </select>
  </label>
  <div data-id="detected" class="gh-auto" aria-live="polite">
    <span>Адрес сервера</span><b data-id="found"></b>
  </div>
  <div data-id="entry" hidden>
  <label for="gh-endpoint">Адрес сервера из лобби</label>
  <input id="gh-endpoint" data-id="host" type="text" autocomplete="off" spellcheck="false" maxlength="32" placeholder="IPv4:порт">
  </div>
  <div class="gh-row gh-gt-status" data-id="gtStatus" hidden>
    <span data-id="gtPhase"></span><b data-id="gtNext"></b>
  </div>
  <div role="alert" data-id="error" class="gh-error"></div>
  <button type="button" data-id="toggle"></button>
  <div data-id="note" class="gh-note"></div>
  <details data-id="gtHistory" class="gh-details" hidden><summary>Последние подключения</summary>
    <div data-id="gtRows" class="gh-gt-rows"></div>
    <small>Последние 15 минут · очищается при остановке GT</small>
  </details>
</section>
<section class="gh-panel gh-dark">
  <div class="gh-row"><div class="gh-head">Трафик WAN</div><small>Мбит/с</small></div>
  <div class="gh-speed">
   <div><span style="color:#5ce7c1">↓ Приём</span><b data-id="rx">—</b></div>
   <div><span style="color:#94baff">↑ Отдача</span><b data-id="tx">—</b></div>
  </div>
  <div class="gh-trace"><canvas data-id="graph" aria-label="Скорость WAN за последнюю минуту"></canvas></div>
  <small data-id="window">Первый замер через 5 секунд</small>
</section>
<section class="gh-panel gh-media">
  <div class="gh-row"><div class="gh-head">Запрет</div><small>Zapret2 · игровой ПК <span data-id="pc"></span></small></div>
  <div class="gh-duo gh-hub">
    <button class="gh-switch" type="button" data-id="zapSwitch" role="switch" aria-checked="false">
      <span><strong data-id="zapLabel">Запрет выключен</strong><small data-id="zapSummary"></small></span><i></i>
    </button>
    <label>Стратегия<select data-id="strategy"><option value="bolvan">Болван · по умолчанию</option><option value="general">Flowseal · General</option><option value="alt">Flowseal · ALT</option><option value="alt2">Flowseal · ALT2</option><option value="alt3">Flowseal · ALT3</option><option value="alt4">Flowseal · ALT4</option><option value="alt5">Flowseal · ALT5</option><option value="alt6">Flowseal · ALT6</option><option value="alt7">Flowseal · ALT7</option><option value="alt8">Flowseal · ALT8</option><option value="alt9">Flowseal · ALT9</option><option value="alt10">Flowseal · ALT10</option><option value="alt11">Flowseal · ALT11</option><option value="alt12">Flowseal · ALT12</option><option value="alt13">Flowseal · ALT13</option><option value="alt14">Flowseal · ALT14</option><option value="fake">Flowseal · Fake TLS Auto</option><option value="fake1">Flowseal · Fake TLS Auto ALT</option><option value="fake2">Flowseal · Fake TLS Auto ALT2</option><option value="fake3">Flowseal · Fake TLS Auto ALT3</option><option value="fake4">Flowseal · Fake TLS Auto ALT4</option><option value="simple">Flowseal · Simple Fake</option><option value="simple1">Flowseal · Simple Fake ALT</option><option value="simple2">Flowseal · Simple Fake ALT2</option><option value="exp">Flowseal · EXP</option></select></label>
  </div>
  <details class="gh-details" data-id="advanced">
    <summary>Game Filter и IPSet <small data-id="detailSummary"></small></summary>
    <div class="gh-duo">
      <label>Game Filter<select data-id="filter"><option value="off">Выключен</option><option value="tcp">Только TCP</option><option value="udp">Только UDP</option><option value="both">TCP + UDP</option></select></label>
      <label>IPSet<select data-id="ipset"><option value="none">None · только домены и голос</option><option value="loaded">Loaded · список Flowseal</option><option value="any">Any · все внешние IPv4</option><option value="own">Свой список IPv4</option></select></label>
      <label>Порты TCP<input type="text" data-id="gtcp" maxlength="180" spellcheck="false" placeholder="1024-65535"></label>
      <label>Порты UDP<input type="text" data-id="gudp" maxlength="180" spellcheck="false" placeholder="1024-65535"></label>
    </div>
    <div class="gh-row gh-tools"><small>Порты и диапазоны через запятую, до 16 на протокол</small><button type="button" class="gh-minor" data-id="resetPorts">Сбросить порты</button></div>
    <div class="gh-duo">
     <label>Добавить IPv4 или сети CIDR<input type="text" data-id="addnet" maxlength="600" placeholder="Адреса через запятую" spellcheck="false"></label>
     <label>Исключить IPv4 или сети CIDR<input type="text" data-id="skipnet" maxlength="600" placeholder="Адреса через запятую" spellcheck="false"></label>
    </div>
    <label>Дополнительные домены<input type="text" data-id="sites" maxlength="840" placeholder="example.com,example.org" spellcheck="false"></label>
    <div class="gh-row gh-tools"><small data-id="ipCount"></small><button type="button" class="gh-minor" data-id="iprefresh">Обновить IPSet</button></div>
    <div data-id="scope" class="gh-note"></div>
  </details>
  <div class="gh-apply">
    <small data-id="choiceNote" aria-live="polite"></small>
    <button type="button" class="gh-secondary" data-id="defaultPair">По умолчанию</button>
    <button type="button" data-id="savePair">Применить</button>
  </div>
  <div class="gh-error" data-id="mediaError" role="alert"></div>
  <div class="gh-note" data-id="mediaNote"></div>
</section>
<section class="gh-panel gh-media">
  <div class="gh-row"><div class="gh-head">Обновления</div><small data-id="lastCheck"></small></div>
  <div class="gh-components">
    <div><small>Стратегии</small><b data-id="flowVer"></b><small data-id="flowResult"></small></div>
    <div><small>Запрет</small><b data-id="zapVer"></b><small data-id="zapResult"></small></div>
    <div><small>GT</small><b data-id="tachVer"></b><small data-id="tachResult"></small></div>
    <div><small>IPSet</small><b data-id="ipVer"></b><small data-id="ipResult"></small></div>
  </div>
  <div class="gh-row gh-upbar">
    <select aria-label="Расписание обновлений" data-id="schedule"><option value="auto">Обновлять автоматически</option><option value="notify">Только проверять</option><option value="never">Вручную</option></select>
    <div class="gh-apply">
      <button type="button" class="gh-secondary" data-id="check">Проверить</button>
      <button type="button" data-id="update">Обновить всё</button>
    </div>
  </div>
  <div data-id="when" class="gh-note"></div>
  <div class="gh-row gh-tools"><small data-id="updateNote" aria-live="polite"></small><button type="button" class="gh-minor" data-id="builtin">Вернуть исходные версии</button></div>
  <div class="gh-error" data-id="updateError" role="alert"></div>
</section>
<section class="gh-panel">
  <div class="gh-row"><div class="gh-head">Сеть</div><small>Состояние</small></div>
  <div class="gh-row gh-stat"><span>Интерфейс LAN</span><b data-id="lan"></b></div>
  <div class="gh-row gh-stat"><span>Интерфейс WAN</span><b data-id="wanDev"></b></div>
  <div class="gh-row gh-stat"><span>Zapret2 · nfqws2</span><b data-id="zap"></b></div>
  <div class="gh-row gh-stat"><span>Работа роутера</span><b data-id="uptime"></b></div>
</section>
<section class="gh-panel">
  <div class="gh-row"><div class="gh-head" data-id="diskLabel">Хранилище</div><div data-id="volume" class="gh-tag"></div></div>
  <div class="gh-track"><div data-id="bar" class="gh-bar"></div></div>
  <small data-id="space"></small>
  <div class="gh-row gh-stat"><span>Архитектура</span><b class="gh-mono" data-id="cpu"></b></div>
  <div class="gh-row gh-stat"><span data-id="coreVersion">Tachyon Core 0.7.7</span><b data-id="core"></b></div>
  <div class="gh-row gh-stat"><span>Доступно ОЗУ</span><b data-id="memory"></b></div>
</section>
</div><div class="gh-foot">Game Hub 1.3.3 Portable · Обновление каждые 5 секунд · GT для игрового ПК</div>`;
    var input=field('host'), btn=field('toggle');
    function gtLabel(v){return v==='Direct'?'Напрямую':v;}
    var auto=initial.busy?!!initial.automatic:true;
    input.value=initial.automatic?'':(initial.server||'');
    function showMode(s){
      var running=!!(s.busy||s.background);
      if(running)auto=!!s.automatic;
      field('entry').hidden=auto;
      field('detected').hidden=!auto;
      field('auto').setAttribute('aria-pressed',String(auto));
      field('manual').setAttribute('aria-pressed',String(!auto));
      field('auto').disabled=field('manual').disabled=running||pending;
      var strategy=field('gtStrategy');
      if(running&&s.strategy)strategy.value=s.strategy;
      strategy.disabled=running||pending||L.hasViewPermission()===false;
      var rotating=strategy.value==='rotate',smart=strategy.value==='smart',live=s.state==='active';
      var found=auto&&live&&s.server;
      field('found').className=found?'gh-mono gh-focus':'';
      txt('found',found||(live?'Жду подключения':running?'…':'Определится в игре'));
      var line;
      if(smart){
        if(!running)line=auto?'Фоновый режим запустится и после перезагрузки. Сначала игра подключается напрямую.':'Сначала напрямую, затем GT1–GT4 для указанного сервера. До перезагрузки.';
        else if(!live)line=s.background&&!s.busy?'Фоновый режим ждёт запуска. Проверь USB и доступность сети.':'Запускаю фоновый режим…';
        else if(s.phase==='steady')line=s.gt==='Direct'?'Пакеты идут напрямую. GT остаётся в режиме ожидания.':'Обмен устойчивый. '+s.gt+' останется до конца подключения.';
        else if(s.phase==='timeout')line='Нет ответа 3 секунды. После обрыва повтори connect в CS2.';
        else if(s.phase==='ended')line='Обмен завершён. Следующая попытка начнётся напрямую.';
        else line='Сначала напрямую. После сбоя повтори connect в CS2. Роутер сам выберет GT1–GT4.';
      }else if(!running)line=rotating?'Включи до входа в CS2. После неудачи повтори connect в игре.':'Выбранный GT останется на всех попытках.';
      else if(!live)line='Дождись готовности игрового профиля.';
      else if(!s.gt)line='Подключайся в CS2. Игровой профиль выбирается на роутере.';
      else if(s.phase==='steady')line='Обмен устойчивый. Профиль закреплён за потоком.';
      else if(rotating)line='Если вход не удался, повтори connect в CS2. Новый UDP-поток получит '+(s.nextGT||'GT1')+'.';
      else line='Фиксированный профиль. Для смены сначала останови GT.';
      txt('note',line);
      var states={steady:'Устойчивый обмен',reply:'Есть ответы',brief:'Были ответы',waiting:'Ждём ответ',past:'Завершено',timeout:'Нет ответа',ended:'Завершено'};
      txt('gtPhase',live&&s.gt?(states[s.phase]||'Подключение'):'');
      txt('gtNext',live&&(rotating||smart&&s.phase==='timeout')&&s.gt&&s.nextGT?'Далее · '+gtLabel(s.nextGT):'');
      field('gtStatus').hidden=!(live&&s.gt);
      var rows=field('gtRows');
      rows.textContent='';
      (s.history||[]).slice(0,6).forEach(function(h){
        var row=document.createElement('div');
        row.className='gh-row gh-stat';
        [gtLabel(h.gt),h.server,states[h.state]||''].forEach(function(v){
          var part=document.createElement('span');part.textContent=v;row.appendChild(part);
        });
        rows.appendChild(row);
      });
      field('gtHistory').hidden=!live||!rows.childNodes.length;
      btn.textContent=running?(s.background?'Остановить фоновый режим':'Остановить GT'):smart?(auto?'Включить фоновый режим':'Включить для сервера'):rotating?'Включить авторотацию':'Включить '+strategy.value;
      tag('state',live?(s.background?'В фоне · Автостарт':gtLabel(s.gt)||'GT готов'):(s.state==='detect'||s.state==='stale')?'Проверь GT':running?'Запуск GT…':'GT выключен',live?'gh-on':'');
    }
    field('gtStrategy').addEventListener('change',function(){showMode(current);});
    ['auto','manual'].forEach(function(k){
      field(k).addEventListener('click',function(){
          if(pending||current.busy||current.background)return;
          auto=k==='auto';showMode(current);
          txt('error',messages[current.state]||'');
          if(!auto)input.focus();
      });
    });
    function txt(id,v){field(id).textContent=v;}
    function tag(id,v,cls){txt(id,v);field(id).className='gh-tag '+(cls||'');}
    function draw(s){
      var now=Date.now(), dt=prev?(now-prev.time)/1000:0;
      if (dt>16 || (prev && (s.rx<prev.rx || s.tx<prev.tx))) {points=[];prev=null;dt=0;}
      if (prev && dt>=1) {
          var p={time:now,rx:(s.rx-prev.rx)*8e-6/dt,tx:(s.tx-prev.tx)*8e-6/dt};
          points.push(p);points=points.filter(function(x){return now-x.time<=60500;});
          ['rx','tx'].forEach(function(k){txt(k,p[k].toFixed(2).replace('.',','));});
          txt('window','Последняя минута · все устройства');
      }
      if (!prev||dt>=1) prev={rx:s.rx,tx:s.tx,time:now};
      var can=field('graph'),w=Math.max(300,can.clientWidth),h=Math.max(100,can.clientHeight);
      can.width=w*2;can.height=h*2;
      var c=can.getContext('2d');c.scale(2,2);
      c.strokeStyle='#2c405b';c.lineWidth=1;
      for(var i=0;i<5;i++){c.beginPath();c.moveTo(0,4+(h-8)*i/4);c.lineTo(w,4+(h-8)*i/4);c.stroke();}
      var peak=points.reduce(function(a,b){return Math.max(a,b.rx,b.tx);},.2)*1.12;
      ['rx','tx'].forEach(function(k,i){
        c.beginPath();c.strokeStyle=i?'#94baff':'#5ce7c1';c.lineWidth=2.2;c.lineJoin='round';
        points.forEach(function(a,j){var x=w*(1-(now-a.time)/60000),y=h-4-a[k]*(h-8)/peak;if(j)c.lineTo(x,y);else c.moveTo(x,y);});
        c.stroke();
      });
    }
    var keys=['strategy','filter','ipset','gtcp','gudp','addnet','skipnet','sites'];
    var factory='bolvan off none 1024-65535 1024-65535 - - -';
    var saving=false,dirty=false,feedback='',requested=0;
    function put(p){var v=p.split(' ');keys.forEach(function(k,i){field(k).value=v[i]==='-'?'':v[i];});}
    function get(){return keys.map(function(k){return field(k).value.toLowerCase().replace(/\s+/g,'')||'-';}).join(' ');}
    function paintMedia(s){
      var stale=s.media==='stale',on=s.media!=='off',other=!on&&s.zap==='up', bad=s.version!=='1.3.3'||!s.params;
      var locked=saving||bad||L.hasViewPermission()===false, blocked=locked||stale||other;
      if(!dirty&&!saving)put(s.params||factory);
      var g=field('filter').value, net=field('ipset').value, loaded=net==='loaded', need=s.needReload&&on;
      field('zapSwitch').setAttribute('aria-checked',String(on&&!stale));
      field('zapSwitch').disabled=locked||other||dirty;
      txt('zapLabel',stale?'Остановить зависший профиль':other?'Запущен вне Game Hub':on?'Запрет включён':'Запрет выключен');
      txt('zapSummary','Discord, YouTube и другие сайты');
      keys.forEach(function(k){field(k).disabled=blocked;});
      field('gtcp').disabled=blocked||g==='off'||g==='udp';
      field('gudp').disabled=blocked||g==='off'||g==='tcp';
      field('addnet').disabled=blocked||!(loaded||net==='own');
      field('resetPorts').disabled=blocked;
      field('savePair').disabled=blocked||(!dirty&&!need);
      txt('savePair',need&&!dirty?'Перезапустить Запрет':'Применить');
      field('defaultPair').disabled=blocked||get()===factory;
      txt('choiceNote',dirty?'Есть несохранённые изменения':feedback||'Flowseal '+s.flow+' · 24 стратегии');
      txt('detailSummary',(g==='off'?'Фильтр выключен':g==='both'?'TCP + UDP':g.toUpperCase())+'  ·  '+({none:'None',any:'Any',loaded:'Loaded',own:'Свой список'}[net]));
      txt('scope',net==='any'?'Any применяет правила ко всем внешним IPv4 на выбранных портах. Это может затронуть другие приложения.':net==='none'?'Работают списки доменов и голос Discord. Для Game Filter выбери список адресов.':net==='own'?'Для своего списка добавь хотя бы один IPv4 или подсеть.':'Game Filter работает по адресам IPSet на выбранных портах. Исключения имеют приоритет.');
      txt('mediaNote',bad?'Загрузи страницу заново через Ctrl+F5.':other?'Этот процесс запущен за пределами Game Hub.':dirty?'После применения активный Запрет перезапустится.':need?'Готовы новые файлы. Примени их сейчас или при следующем включении.':'Настройки сохраняются. После перезагрузки роутера Запрет включается вручную.');
      var n=Number(s.count||0).toLocaleString('ru-RU');
      txt('ipCount','В списке Flowseal '+n+' сетей IPv4');
      txt('flowVer','Flowseal '+s.flow);txt('zapVer','Zapret2 '+s.zapver);txt('tachVer','Tachyon '+s.tach);txt('ipVer',n+' сетей');
      txt('coreVersion','Tachyon Core '+(s.liveCore||s.tach||''));
      if(s.updateBusy)requested=0;
      var checking=s.updateBusy||Date.now()<requested, parts=(s.report||'').split('\n'), time=parts.shift();
      var notes={same:'Актуально',found:'Доступно',updated:'Обновлено',offline:'Нет связи с источником',incompatible:'Проверка не пройдена',digest:'Не совпал SHA-256',space:'Мало места или ОЗУ',error:'Ошибка'};
      var answers={};
      parts.forEach(function(row){var a=row.split(' ');if(notes[a[1]])answers[a[0]]=notes[a[1]]+(a[1]==='found'&&a[2]!=='-'?' '+a[2]:'');});
      ['ip','flow','zap','tach'].forEach(function(k){txt(k+'Result',answers[k]||'');});
      txt('lastCheck',checking?'Идёт проверка…':time?'Последняя операция · '+time:'Проверок ещё не было');
      if(!saving)field('schedule').value=s.schedule||'auto';
      field('schedule').disabled=locked;
      txt('when',(s.schedule==='never'?'Расписание выключено.':'Воскресенье, 04:17 по времени роутера.')+' Панель Game Hub обновляется вручную.');
      txt('updateNote',checking?'Можно закрыть вкладку. Результат сохранится на роутере.':s.liveCore&&s.liveCore!==s.tach?'Сейчас GT использует '+s.liveCore+'. Новое ядро загрузится при следующем запуске.':'Новые версии используются при следующем запуске компонентов.');
      ['check','update','iprefresh','builtin'].forEach(function(k){field(k).disabled=locked||checking;});
      field('builtin').hidden=!s.custom;
    }
    function draft(k){
        if(k==='filter'&&field(k).value!=='off'&&field('ipset').value==='none')field('ipset').value='loaded';
        if(k==='ipset'&&field(k).value==='none')field('filter').value='off';
        dirty=get()!==current.params;feedback='';txt('mediaError','');paintMedia(current);
    }
    function act(mode,update){
       if(saving)return;
       var p=get(), err=update?'updateError':'mediaError';
       if(mode==='configure'&&field('ipset').value==='own'&&!field('addnet').value.trim()){txt(err,'Добавь адреса для своего списка IPSet.');return;}
       if(mode==='configure'&&field('ipset').value==='any'&&!window.confirm('Применить правила ко всем внешним IPv4 на выбранных портах?'))return;
       if(mode==='builtin'&&!window.confirm('Вернуть встроенные версии и перейти на режим «Только проверять»?'))return;
       saving=true;feedback='';txt(err,'');paintMedia(current);
       media(mode,mode==='configure'?p:'').then(function(reply){
         var msgs={busy:'Дождись завершения текущей операции.',missing:'Не найдены файлы Zapret2 или списки.',syntax:'Профиль не прошёл проверку. Предыдущие настройки сохранены.',storage:'Не удалось записать настройки.',invalid:'Проверь диапазоны портов (1–65535), адреса IPv4 и домены.',ranges:'Проверь диапазоны портов. Они не должны пересекаться.',conflict:'Другой процесс уже использует Запрет.',cleanup:'Не удалось полностью остановить профиль.',restored:'Запуск не удался. Предыдущие настройки восстановлены.'};
         if(!reply||reply.result!=='ok'){txt(err,msgs[reply&&reply.result]||'Проверь журнал Game Hub на роутере.');return;}
         if(!update){dirty=false;if(mode==='configure')feedback='Настройки сохранены';}
         if(['check','update','builtin','iprefresh'].indexOf(mode)>=0)requested=Date.now()+3200;
       }).catch(function(){txt(err,'Проверь подключение к LuCI.');}).finally(function(){saving=false;refresh();});
    }
    keys.forEach(function(k){field(k).addEventListener(field(k).tagName==='INPUT'?'input':'change',function(){draft(k);});});
    field('resetPorts').addEventListener('click',function(){field('gtcp').value=field('gudp').value='1024-65535';draft();});
    field('defaultPair').addEventListener('click',function(){put(factory);draft();});
    field('savePair').addEventListener('click',function(){act(dirty?'configure':'reload');});
    field('zapSwitch').addEventListener('click',function(){act(current.media==='off'?'on':'off');});
    field('schedule').addEventListener('change',function(){act(this.value,true);});
    ['check','update','iprefresh','builtin'].forEach(function(k){field(k).addEventListener('click',function(){act(k,true);});});
    function render(s){
      if(!s || !s.version)throw Error('offline');
      current=s;paintMedia(s);
      var on=s.state==='active',busy=!!(s.busy||s.background),waiting=busy&&!on;
      if(busy && !s.automatic && s.server) input.value=s.server;
      input.disabled=busy||pending;
      tag('online',s.wan?'●  WAN подключён':'Нет сигнала WAN',s.wan?'gh-on':'gh-warn');
      showMode(s);
      txt('path',on?(s.phase==='ended'?'Ожидание':gtLabel(s.gt)||'Ожидание'):waiting?'…':'Без GT');
      btn.className=busy?'gh-stop':'';
      btn.disabled=pending||L.hasViewPermission()===false||(!busy&&!s.ready);
      txt('error',messages[s.state]||(!s.ready&&!busy?'Проверь хранилище и файл Tachyon.':''));
      txt('pc',s.client);txt('client',s.client);
      txt('lan',s.lanName+(s.lan>0?' · '+s.lan+' Мбит/с':''));
      txt('wanDev',s.wanName);txt('cpu',s.arch);
      txt('diskLabel',s.store==='ram'?'Кеш в ОЗУ':s.store==='internal'?'Память роутера':s.store);
      txt('zap',s.zap==='up'?'Процесс запущен':s.zap==='absent'?'Не обнаружен':'Процесс не запущен');
      txt('uptime',Math.floor(s.up/3600)+' ч '+Math.floor(s.up%3600/60)+' мин');
      tag('volume',s.volume?'Доступно':'Недоступно',s.volume?'gh-on':'gh-warn');
      field('bar').style.width=(s.total?Math.max(0,100-100*s.free/s.total):0)+'%';
      txt('space',s.total?'Свободно '+(s.free/1073741824).toFixed(1)+' из '+(s.total/1073741824).toFixed(1)+' ГиБ':'Данные недоступны');
      txt('core',on?'Работает':s.ready?(s.cached?'Готово':'Загрузка при старте'):'Файл не найден');
      txt('memory',Math.floor(s.memory/1024)+' МиБ');
      draw(s);
    }
    function refresh(){
       var seq=++req;
       return info().then(function(s){if(seq===req)render(s);}).catch(function(){
          if(seq!==req)return;
          tag('online','Нет связи с LuCI','gh-warn');btn.disabled=true;app.querySelectorAll('.gh-media button,.gh-media select,.gh-media input').forEach(function(e){e.disabled=true;});
          txt('error','Не удалось получить состояние. Проверь подключение и вход в LuCI.');
       });
    }
    btn.addEventListener('click',function(){
       if(pending)return;
       var closing=!!(current.busy||current.background), value=input.value.trim().replace(/^connect\s+/i,'');
       if(!closing&&!auto&&!/^(?:[0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{4,5}$/.test(value)){txt('error',messages.address);return;}
       if(closing&&!window.confirm('Остановить GT и отключить его автозапуск? Подключение через GT может прерваться.')) return;
       pending=true;btn.disabled=true;input.disabled=true;
       field('auto').disabled=field('manual').disabled=field('gtStrategy').disabled=true;
       btn.textContent=closing?'Останавливаем…':'Проверяем профиль…';
       (closing?stop():start(auto?'auto':value,field('gtStrategy').value)).then(function(reply){
          if(!reply || reply.result!=='ok')throw Error(messages[reply&&reply.result]||messages.failed);
          return new Promise(function(done){setTimeout(done,1500);});
       }).catch(function(e){ui.addNotification(null,E('p',{},[document.createTextNode(e.message)]),'error');})
         .finally(function(){pending=false;refresh();});
    });
    render(initial);
    poll.add(refresh,5);
    return app;
 },
 handleSaveApply:null,handleSave:null,handleReset:null
});
