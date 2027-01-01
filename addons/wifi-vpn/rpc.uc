// SPDX-License-Identifier: GPL-3.0-only
'use strict';
import { cursor } from 'uci';
import { access, popen, readfile } from 'fs';

function words(v) {
    return type(v)=='array' ? v : split(v || '', /[ ,]+/);
}
// The add-on manages one existing pzawg setup only. No user-supplied UCI names.
function canUndo() {
    if(!access('/etc/pzawg-previous/network')) return false;
    let wanted=trim(readfile('/etc/pzawg-previous/after') || '');
    if(length(wanted)!=64)return false;
    let f=popen('sha256sum /etc/config/network','r');
    if(!f)return false;
    let sum=substr(f.read('all') || '',0,64);
    f.close();
    return wanted===sum;
}
function scope() {
    let c=cursor(), networks={}, names={}, ssid='', peer=0, full=false, mixed=false;
    if (c.get('network','pzawg','proto')!='amneziawg') return { result:'scope' };
    c.foreach('network','interface',function(s) {
        if (s.device=='br-pzvpn') networks[s['.name']]=true;
    });
    c.foreach('network','amneziawg_pzawg',function(s) {
        peer++;
        full=index(words(s.allowed_ips),'0.0.0.0/0')>=0;
    });
    c.foreach('wireless','wifi-iface',function(s) {
        if (s.mode!='ap' || !s.ssid) return;
        let ns=words(s.network);
        for (let n in ns) if (networks[n]) {
            if (length(ns)!=1) mixed=true;
            names[s.ssid]=true;
            ssid=s.ssid;
        }
    });
    if (mixed || length(keys(names))!=1 || peer!=1 || !full) return { result:'scope' };
    return {result:'ok', ssid:ssid, backup:canUndo()};
}

function ipv4(v) {
    let parts=split(v,'.');
    if(length(parts)!=4) return false;
    for(let n in parts) if(!match(n,/^(0|[1-9][0-9]{0,2})$/) || int(n)>255) return false;
    return true;
}
function interval(v, limit) {
    let p=split(replace(v,/[ \t]+-[ \t]*|-[ \t]+/g,'-'),'-');
    if(length(p)>2) return null;
    for(let n in p) if(!match(n,/^[0-9]{1,10}$/) || int(n,10)>limit) return null;
    if(length(p)==2 && int(p[0],10)>int(p[1],10))return null;
    return join('-',p);
}
function profile(text) {
    if(type(text)!='string' || !length(text) || length(text)>65536) return null;
    let section='', values={}, seen={}, lines=[], extras={
        headerprotectionkey:'header_protection_key', rekeyaftertime:'rekey_after_time',
        rekeytimeout:'rekey_timeout', rejectaftertime:'reject_after_time', keepalivetimeout:'keepalive_timeout',
        maxhandshakeattempts:'max_handshake_attempts', contentpaddingaddition:'content_padding_addition',
        randomtrailers:'random_trailers', disablecookies:'disable_cookies'
    };
    for(let raw in split(text,'\n')){
        let line=trim(replace(raw,/[#;].*$/,''));
        if(!length(line)) continue;
        let head=lc(line);
        if(head=='[interface]' || head=='[peer]'){
            if(seen[head]) return null;
            section=head;
            seen[head]=true;
            continue;
        }
        let eq=index(line,'=');
        if(eq<1) return null;
        let k=lc(trim(substr(line,0,eq))), v=trim(substr(line,eq+1));
        if(section=='[interface]'){
            if(!extras[k] && !match(k,/^(address|dns|privatekey|listenport|mtu|jc|jmin|jmax|s[1-4]|h[1-4]|i[1-5])$/))return null;
        }else if(section!='[peer]' || !match(k,/^(publickey|presharedkey|allowedips|endpoint|persistentkeepalive)$/)) return null;
        if(!length(v) && match(k,/^i[1-5]$/)) continue;
        if(!length(v) || length(v)>4096 || match(v,/[[:cntrl:]]/)) return null;
        if(values[k]!=null){
            if(k!='address' && k!='allowedips' && k!='dns') return null;
            v=values[k]+','+v;
        }
        values[k]=v;
    }
    if(!values.privatekey || !values.publickey || !values.endpoint || !values.address ||
        index(words(values.allowedips),'0.0.0.0/0')<0) return null;
    let addr='';
    for(let a in words(values.address)){
        if(!length(a) || index(a,':')>=0)continue;
        let p=split(a,'/');
        if(length(p)>2 || length(addr) || !ipv4(p[0]) ||
           (length(p)==2 && !match(p[1],/^([1-9]|[12][0-9]|3[0-2])$/)))return null;
        addr=p[0]+'/'+(p[1]||'32');
    }
    if(!length(addr))return null;
    let ep=split(values.endpoint,':');
    if(length(ep)!=2 || length(ep[0])>253 || !match(ep[0],/^[A-Za-z0-9][A-Za-z0-9.-]*$/) ||
        !match(ep[1],/^[0-9]{1,5}$/) || int(ep[1],10)<1 || int(ep[1],10)>65535) return null;
    let keep=values.persistentkeepalive ?? '25';
    keep=lc(keep)=='off'?'0':interval(keep,65535);
    if(keep==null) return null;
    push(lines,'addresses '+addr,'endpoint_host '+ep[0],'endpoint_port '+ep[1],'persistent_keepalive '+keep);
    for(let k,v in values){
        let key=extras[k] || k;
        if(match(k,/^(privatekey|publickey|presharedkey|headerprotectionkey)$/)){
            if(!match(v,/^[a-zA-Z0-9+\/]{43}=$/)) return null;
            if(k!='headerprotectionkey') key=replace(k,/key$/,'_key');
        }else if(match(k,/^i[1-5]$/)){
            if(!match(v,/^[ A-Za-z0-9<>:.,\/+_=-]+$/))return null;
        }else if(match(k,/^(jc|jmin|jmax|s[1-4])$/)){
            if(!match(v,/^[0-9]{1,5}$/) || int(v,10)>65535)return null;
        }else if(match(k,/^h[1-4]$/)){
            v=interval(v,4294967295);
        }else if(k=='randomtrailers' || k=='disablecookies'){
            if(!match(lc(v),/^(true|false|1|0)$/))return null;
            v=(lc(v)=='true'||v=='1')?'1':'0';
        }else if(extras[k]){
            v=interval(v,65535);
        }else continue;
        if(v==null) return null;
        push(lines,key+' '+v);
    }
    return join('\n',lines)+'\n';
}
function premiumState() {
    let p=popen('/usr/libexec/gamehub-amz status 2>/dev/null','r');
    if(!p)return {result:'failed'};
    let t=p.read('all');
    p.close();
    try {return json(t);}catch(e){return {result:'failed'};}
}
function save(req, restore) {
    let s=scope();
    if(s.result!='ok' || req.args.ssid!==s.ssid) return {result:'scope'};
    if(access('/var/run/ghpz.lock')||access('/var/run/gamehub-install.lock')||premiumState().busy) return {result:'busy'};
    let data=restore?'':profile(req.args.config);
    if(data==null)return {result:'format'};
    // Fixed command, no configuration in command arguments, RPC replies or log lines.
    let p=popen('/usr/libexec/gamehub-wifi '+(restore?'rollback':'install')+' >/dev/null 2>&1','w');
    if(!p) return {result:'failed'};
    let sent=!length(data) || p.write(data)==length(data);
    let status=p.close();
    if(!sent || status!=0)return {result:(status==2?'restart':'failed')};
    return {result:'ok'};
}
function manage(req) {
    let v=req.args, s=scope();
    if (s.result!='ok' || v.ssid!==s.ssid) return {result:'scope'};
    if (access('/var/run/gamehub-install.lock')||access('/var/run/ghpz.lock'))return {result:'busy'};
    if (index(['link','sync','select','backup','ping','forget'],v.op)<0 ||
        type(v.country)!='string'||type(v.key)!='string'||
        (length(v.country) && !match(v.country,/^[A-Z]{2}$/)) ||
        (v.op=='link' ? (length(v.key)>16384 || index(v.key,'vpn://')!=0) : length(v.key)!=0))return {result:'invalid'};
    let p=popen('/usr/libexec/gamehub-amz submit >/dev/null 2>&1','w');
    if(!p)return {result:'failed'};
    let data=sprintf('%J',{SSID:s.ssid,Op:v.op,Country:v.country,Key:v.key});
    let ok=p.write(data)==length(data);
    let status=p.close();
    return {result:ok&&status==0?'ok':(status==2?'busy':'failed')};
}
return {gamehubwifi:{
    premium:{call:function(){return premiumState();}},
    manage:{args:{ssid:'',op:'',country:'',key:''},call:manage},
    scope:{call:function(){return scope();}},
    replace:{args:{ssid:'',config:''},call:function(req){return save(req,false);}},
    undo:{args:{ssid:''},call:function(req){return save(req,true);}}
}};
