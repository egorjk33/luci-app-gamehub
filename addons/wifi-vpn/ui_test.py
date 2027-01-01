"""Offline smoke tests for the Wi-Fi card in the existing Game Hub view."""
from pathlib import Path
import shutil
import sys
from playwright.sync_api import sync_playwright

base=Path(__file__).resolve().parent
src=Path(sys.argv[1]) if len(sys.argv)>1 else base.parent.parent/'src/luci/view.js'
js=src.read_text().replace('    return app;', (base/'panel.js').read_text().replace('/*PREMIUM*/',(base/'premium.js').read_text())+'\n    return app;')
with sync_playwright() as ctx:
    b=ctx.chromium.launch(executable_path=shutil.which('chromium'))
    p=b.new_page(viewport={'width':1090,'height':750},color_scheme='dark')
    p.set_default_timeout(2800)
    errors=[]
    p.on('pageerror',lambda e: errors.append(e))
    p.set_content('<!doctype html><meta charset="UTF-8"><style>body{background:#101b2c;margin:12px}</style><main></main>')
    p.evaluate("""() => {
        window.L={hasViewPermission:()=>true};window.E=(name,attr)=>Object.assign(document.createElement(name),attr);
        window.state={version:'1.3.3',client:'10.44.22.116',lanName:'br-home',wanName:'uplink',arch:'mipsel',store:'internal',cached:true,params:'bolvan off none 1024-65535 1024-65535 - - -',flow:'2.0.0',zapver:'1.0.9',tach:'0.7.7',count:26485,schedule:'auto',report:'',media:'both',rx:0,tx:0,state:'off',server:'',memory:146000,lan:1000,wan:true,awg:true,up:863,ready:true,volume:true,free:30990296832,total:31036538880,zap:'up'};
        window.sends=[];
        window.rpc={declare:(p)=>async (...args)=>{
          if(p.method=='premium') return {linked:true,active:"DE",backup:"",connected:true,busy:false,probed:Date.now()/1000,ping:"52.3",synced:Date.now()/1000,list:[{code:'DE',proto:'awg'},{code:'NL',proto:'awg'},{code:'JP',proto:''}]};
          if(p.method=='status') return state;
          if(p.method=='scope') return {result:'ok',ssid:'WiFi_VPN',backup:false};
          sends.push({op:p.method,args:args});
          return {result:'ok'};
        }};
        window.view={extend:x=>x};window.poll={add:fn=>window.refresh=fn};window.ui={addNotification:()=>{}};
        window.confirm=()=>true;
    }""")
    p.evaluate("""async src=>{const hub=new Function(src)();document.querySelector('main').appendChild(hub.render(await hub.load()));}""",js)
    panel=p.locator('.gh-vpn')
    assert panel.is_visible()
    file=panel.locator('input[type=file]')
    save=panel.locator('.gh-save')
    undo=panel.locator('.gh-undo')
    assert save.is_disabled() and not undo.is_visible()
    def choose(name,data):
        file.set_input_files({'name':name,'mimeType':'text/plain','buffer':data})
    choose('other.txt',b'x')
    assert save.is_disabled()
    choose('empty.conf',b'[Interface]')
    save.click()
    assert p.evaluate('sends.length')==0
    choose('DE.conf',b'# private-comment\r\n[Interface]\r\nPrivateKey = hidden\r\n[Peer]\r\n')
    p.evaluate('async()=>await refresh()')
    assert save.is_enabled() and 'DE.conf' in panel.inner_text()
    if len(sys.argv)>2:
        panel.screenshot(path=sys.argv[2])
    for width in [340,410,690,930]:
        p.set_viewport_size({'width':width,'height':720})
        assert p.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
    save.click()
    undo.wait_for(state='visible')
    assert p.evaluate('sends.length===1 && sends[0].args[0]==="WiFi_VPN" && !sends[0].args[1].includes("private-comment")')
    assert 'hidden' not in panel.inner_text()
    undo.click()
    assert p.evaluate('sends.length===2 && sends[1].op==="undo"')
    assert panel.locator('[data-a=keyline]').is_hidden()
    assert panel.locator('#gh-country option[value=JP]').is_disabled()
    panel.locator('#gh-country').select_option('NL')
    panel.locator('[data-a=select]').click()
    assert p.evaluate('sends[2].op==="manage" && JSON.stringify(sends[2].args)===JSON.stringify(["WiFi_VPN","select","NL",""])')
    assert not errors,errors
    print('UI passed for '+src.name)
    b.close()
