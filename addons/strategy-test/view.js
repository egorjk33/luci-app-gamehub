// SPDX-License-Identifier: GPL-3.0-only
'use strict';
'require view';
'require rpc';
'require poll';
var api={};
['status','quick','full','cancel'].forEach(function(k) {
    api[k]=rpc.declare({object:'ghstrategy',method:k,reject:true});
});
function label(id) {
    var titles={direct:'Напрямую · начало',end:'Напрямую · конец',bolvan:'Болван',general:'General',init:'Подготовка'};
    var m=/^(fake|simple)([1-4]?)$/.exec(id);
    if(m) return (m[1]==='fake'?'Fake TLS Auto':'Simple Fake')+(m[2]?' ALT'+(m[2]==='1'?'':m[2]):'');
    return titles[id]||String(id||'').toUpperCase();
}
var phases={
 wan:"Проверь IPv4 на WAN.",idle:'Выбери проверку', done:'Проверка завершена', cancelled:'Проверка остановлена',
 busy:'Идёт обновление или настройка Запрета. Повтори позже.',
 occupied:'Тестовая очередь занята. Перезапусти проверку позже.',
 memory:'Осталось меньше 32 МиБ свободной памяти. Тест остановлен.',
 timeout:'Вышло время проверки. Показаны полученные результаты.',
 version:'Не удалось загрузить профили. Проверь версию Game Hub и файлы Запрета.',
 nft:'Не удалось создать тестовое правило nftables.', engine:'Не запустился тестовый экземпляр Запрета.',
 cleanup:'Не удалось завершить тестовый процесс. Перезагрузи роутер, когда будет удобно.',
 failed:'Не удалось начать тест.', error:'Проверка прервана.'
};
var errors={'curl-6':'Ошибка DNS','curl-7':'Нет связи','curl-28':'Таймаут','curl-35':'Сбой TLS','curl-45':'Ошибка WAN','curl-60':'Сертификат','curl-84':'Порт занят',engine:'Сбой профиля',unverified:'Нет подтверждения',reply:'Другой ответ'};
function ok(a){return /^\d+$/.test(a);}
return view.extend({
 load:function(){return api.status();},
 render:function(initial){
    var root=E('div',{id:'ghprobe'}), pending=false, last=0;
    root.innerHTML="<style>\n#ghprobe{max-width:960px;margin:auto;padding:12px 0;line-height:1.55}\n#ghprobe .gbox{background:#132237;color:#eaf4ff;padding:22px;border-radius:16px;margin-bottom:16px}\n#ghprobe .gbox strong{font-size:1.2em;color:#fff}\n#ghprobe .gbox p{color:#c7d6ea;margin:.7em 0}\n#ghprobe .gactions{display:flex;gap:8px;flex-wrap:wrap;margin:16px 0}\n#ghprobe .gactions button{font:inherit;border:0;background:#334861;color:#fff;border-radius:8px;padding:9px 14px;cursor:pointer}\n#ghprobe .gactions button:first-child{background:#087568}\n#ghprobe .gactions button:disabled{opacity:.5;cursor:default}\n#ghprobe .gline{display:flex;justify-content:space-between;gap:12px}\n#ghprobe .gbar{height:5px;background:#394c62;border-radius:4px;overflow:hidden;margin:9px 0}\n#ghprobe .gbar div{background:#56e2ca;height:100%;transition:width .25s}\n#ghprobe .gbox [data-key=summary]{color:#75f1d8}\n#ghprobe table{border-collapse:collapse;width:100%;min-width:410px}\n#ghprobe td,#ghprobe th{text-align:left;padding:10px 8px;border-bottom:1px solid #8094ac55}\n#ghprobe .ghpass{color:#078275;background:#2dc19314;font-weight:bold}\n@media(prefers-color-scheme:dark){#ghprobe .ghpass{color:#20ae96}}\n</style>\n<div class=\"gbox\">\n<strong>Game Hub · Тест стратегий</strong>\n<p>Проверяем HTTPS на роутере. Запрет на устройствах продолжит работать с выбранной стратегией. До конца теста изменение его настроек будет занято.</p>\n<div class=\"gactions\"><button type=\"button\" data-key=\"quick\">Быстрый тест</button><button type=\"button\" data-key=\"full\">Все 25 стратегий</button><button type=\"button\" data-key=\"cancel\">Остановить</button></div>\n<div class=\"gline\" role=\"status\"><span data-key=\"state\"></span><span data-key=\"count\"></span></div>\n<div class=\"gbar\"><div data-key=\"bar\"></div></div>\n<div data-key=\"notice\" role=\"alert\"></div>\n<div data-key=\"summary\"></div><div data-key=\"hint\"></div>\n</div>\n<p>Быстрый тест проверяет выбранный профиль, Болвана, General, ALT11, Fake TLS Auto и Simple Fake. Дубли пропускаются. В начале и конце идёт проверка напрямую.</p>\n<div style=\"overflow-x:auto\"><table><thead><tr><th>Стратегия</th><th>YouTube</th><th>Discord</th></tr></thead><tbody data-key=\"rows\"></tbody></table></div>\n<p>Время указано для одного HTTPS-запроса. Проверяем ответ YouTube и адрес шлюза Discord. Воспроизведение видео, голос, QUIC и игровой трафик проверяй отдельно. «Нет подтверждения» означает, что тестовая очередь не увидела запрос.</p>\n<p><a data-key=\"hub\">Вернуться в Game Hub</a> · Профиль можно выбрать вручную. Результаты хранятся в ОЗУ до следующего теста или перезагрузки.</p>\n";
    var get=function(k){return root.querySelector('[data-key="'+k+'"]');};
    get('hub').href=L.url('admin/services/gamehub');
    function paint(d){
        var parts=d.state.split(' '), state=parts[0], running=!!d.running;
        get('state').textContent=running?'Проверяем · '+label(parts[3]):phases[state]||'Ждём обновления';
        get('count').textContent=parts[2]>0?parts[1]+' / '+parts[2]:'';
        get('bar').style.width=(parts[2]>0?100*Number(parts[1])/Number(parts[2]):0)+'%';
        get('quick').disabled=get('full').disabled=pending||running;
        get('cancel').disabled=pending||!running;
        var hits=[],controls=[],body=get('rows');
        body.textContent='';
        (d.rows||'').split('\n').forEach(function(line){
            var cells=line.trim().split(' ');
            if(cells.length!==3)return;
            var id=cells[0], both=ok(cells[1])&&ok(cells[2]), direct=id==='direct'||id==='end';
            if(direct)controls.push(both);
            else if(both)hits.push(label(id));
            var tr=E('tr',{},[E('td',{},label(id)+(id===parts[4]?' · выбран':''))]);
            cells.slice(1).forEach(function(a){
                tr.appendChild(E('td',{'class':ok(a)?'ghpass':''},ok(a)?'✓ '+a+' мс':errors[a]||a));
            });
            body.appendChild(tr);
        });
        get('summary').textContent=hits.length?'Оба сайта ответили · '+hits.join(', '):state==='done'?'Ни один профиль не дал двух подтверждённых ответов.':'';
        get('hint').textContent=controls.length===2?(controls[0]&&controls[1]?'Оба сайта открылись напрямую в начале и конце теста.':controls[0]!==controls[1]?'Прямые проверки различаются. Повтори тест перед выбором.':''):'';
    }
    function refresh(){
        if(pending)return;
        var id=++last;
        return api.status().then(function(d){if(id===last){paint(d);get('notice').textContent='';}}).catch(function(){get('notice').textContent='Нет связи с LuCI. Повторяем запрос…';});
    }
    ['quick','full','cancel'].forEach(function(k){
        get(k).onclick=function(){
            if(pending)return;
            pending=true;last++;
            get('notice').textContent=k==='cancel'?'Завершаем запрос…':'Запускаем…';
            api[k]().then(function(d){
                if(d.result!=='ok')get('notice').textContent=phases[d.result]||phases.failed;
            }).catch(function(){get('notice').textContent='Проверь сеанс LuCI и права на запуск.';})
              .then(function(){setTimeout(function(){pending=false;refresh();},700);});
        };
    });
    paint(initial);poll.add(refresh,3);
    return root;
 },
 handleSave:null,handleSaveApply:null,handleReset:null
});
