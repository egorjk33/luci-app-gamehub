from playwright.sync_api import sync_playwright
from pathlib import Path
import sys
import os
import shutil
root = Path(__file__).resolve().parents[1]
screenshots = '--screenshots' in sys.argv
assets = root / 'docs/assets'
src=(Path(__file__).resolve().parents[1]/'src/luci/view.js').read_text(encoding='utf-8')
with sync_playwright() as ctx:
 b=ctx.chromium.launch(executable_path=shutil.which('chromium'))
 page=b.new_page(viewport={'width':1140,'height':665},color_scheme='dark',device_scale_factor=1)
 errors=[]
 page.on('pageerror',lambda e: errors.append(e))
 page.set_content("""<!doctype html><html lang="ru"><meta charset="utf-8"><style>body{margin:0;padding:24px 26px;background:#101b2c}</style><main></main></html>""")
 page.evaluate("""() => {
 window.L={hasViewPermission:()=>true};window.E=(name,attr)=>Object.assign(document.createElement(name),attr);
 window.state={version:'1.3.3',client:'10.44.22.116',lanName:'br-home',wanName:'uplink',arch:'x86_64',store:'internal',cached:true,params:'bolvan off none 1024-65535 1024-65535 - - -',flow:'2.0.0',zapver:'1.0.9',tach:'0.7.7',count:26485,schedule:'auto',report:'',media:'both',rx:0,tx:0,state:'off',server:'',memory:146000,lan:1000,wan:true,awg:true,up:863,ready:true,volume:true,free:30990296832,total:31036538880,zap:'up'};
 window.rpc={declare:(p)=>async (ip,d,y)=>{if(p.method=='status')return state;
 if(p.method=='media'){if(ip==='configure')state.params=d;else if(ip==='on'||ip==='off'){state.media=ip==='on'?'both':'off';state.zap=ip==='on'?'up':'down';}else state.schedule=ip;}else if(p.method=='start'){state.strategy=d;state.automatic=ip==='auto';state.server=state.automatic?'':ip;state.busy=true;state.state='active';}else if(p.method=='stop'){state.busy=false;state.state='off';}
 return {result:'ok'}}};window.view={extend:x=>x};window.poll={add:fn=>window.refresh=fn};window.ui={addNotification:()=>{}};
 window.clock=Date.now();Date.now=()=>window.clock;
 }""")
 page.evaluate("""async src=>{const hub=new Function(src)();document.querySelector('main').appendChild(hub.render(await hub.load()));
 for(const rate of [6,12,10,7,9,20,19,23,21,16,19,24,21]){clock+=5000;state.rx+=rate*625000;state.tx+=(rate%7+1)*625000;await refresh()}}""",src)


 assert '10.44.22.116' in page.locator('body').inner_text()
 f=lambda k: page.locator('[data-id='+k+']')
 page.set_default_timeout(3000)
 assert f('strategy').locator('option').count()==25
 assert page.locator('button[role=switch]').count()==1
 assert f('gtStrategy').input_value()=='smart'
 assert f('gtStrategy').locator('option').count()==6
 page.evaluate('window.confirm=()=>true')
 f('toggle').click()
 page.wait_for_function("state.busy && !document.querySelector('[data-id=toggle]').disabled")
 assert page.evaluate("state.strategy==='smart' && state.automatic")
 page.evaluate("""async()=>{Object.assign(state,{background:true,gt:'Direct',phase:'steady',server:'203.0.113.42:27039',nextGT:'Direct',
 history:[{server:'203.0.113.42:27039',gt:'Direct',state:'steady'}]});await refresh()}""")
 assert f('path').text_content()=='Напрямую'
 assert f('gtNext').text_content()==''
 assert 'Автостарт' in f('state').text_content()
 if os.environ.get('SNAPS'):
  page.locator('.gh-panel').first.screenshot(path=os.path.join(os.environ['SNAPS'],'direct.png'))
 page.evaluate("""async()=>{Object.assign(state,{phase:'timeout',nextGT:'GT1'});await refresh()}""")
 assert 'GT1' in f('gtNext').text_content()
 page.evaluate("""async()=>{Object.assign(state,{gt:'GT1',nextGT:'GT2',
 history:[{server:'203.0.113.42:27039',gt:'GT1',state:'brief'},{server:'203.0.113.42:27039',gt:'Direct',state:'past'}]});await refresh()}""")
 assert 'GT2' in f('gtNext').text_content()
 if os.environ.get('SNAPS'):
  page.locator('.gh-panel').first.screenshot(path=os.path.join(os.environ['SNAPS'],'retry.png'))
 page.evaluate('state.background=false')
 f('toggle').click()
 page.wait_for_function("!state.busy && !document.querySelector('[data-id=gtStrategy]').disabled")
 for mode in ['GT3','rotate']:
  f('gtStrategy').select_option(mode)
  f('toggle').click()
  page.wait_for_function("state.busy && document.querySelector('[data-id=toggle]').textContent.includes('Остановить')")
  assert page.evaluate('state.strategy')==mode and page.evaluate('state.automatic')
  assert f('gtStrategy').is_disabled()
  page.evaluate('''async()=>{Object.assign(state,{gt:state.strategy==='rotate'?'GT1':state.strategy,
   server:'203.0.113.42:27039',nextGT:'GT2',phase:'brief',
   history:[{gt:'GT1',server:'203.0.113.42:27039',state:'brief'}]});await refresh()}''')
  assert f('gtRows').locator('.gh-row').count()==1
  assert ('GT2' in f('gtNext').text_content())==(mode=='rotate')
  f('toggle').click()
  page.wait_for_function("!state.busy && !document.querySelector('[data-id=gtStrategy]').disabled")
 if screenshots:
  page.evaluate('''async () => {
    Object.assign(state,{client:'192.168.10.25',lanName:'br-lan',wanName:'wan',store:'/mnt/usb',
      state:'active',busy:true,strategy:'rotate',gt:'GT2',nextGT:'GT2',phase:'steady',
      history:[{gt:'GT2',server:'203.0.113.42:27039',state:'steady'},{gt:'GT1',server:'203.0.113.42:27039',state:'past'}],server:'203.0.113.42:27039',automatic:true,up:50835,
      report:'2026-12-27 04:17\\nflow same -\\nzap same -\\ntach same -\\nip same -'});
    clock+=5000;state.rx+=12*625000;state.tx+=4*625000;await refresh();
  }''')
  top = page.locator('.gh-media').first.bounding_box()
  page.screenshot(path=str(assets/'dashboard.png'),clip={'x':0,'y':0,'width':1140,'height':top['y']+top['height']+12},full_page=True)
  page.screenshot(path=str(assets/'overview.png'),full_page=True)
 page.locator('.gh-media .gh-details summary').click()
 f('strategy').select_option('alt11')
 f('filter').select_option('udp')
 assert f('ipset').input_value()=='loaded'
 f('gudp').fill('3020,3100-3200')
 page.evaluate('async()=>await refresh()')
 assert f('gudp').input_value()=='3020,3100-3200'
 f('savePair').click()
 assert page.evaluate('state.params')=='alt11 udp loaded 1024-65535 3020,3100-3200 - - -'
 if screenshots:
  page.locator('.gh-media').first.screenshot(path=str(assets/'profiles.png'))
 f('zapSwitch').click()
 assert page.evaluate('state.media')=='off'
 f('ipset').select_option('own')
 f('addnet').fill('1.1.1.1,8.8.8.0/24')
 f('savePair').click()
 assert '8.8.8.0/24' in page.evaluate('state.params')
 f('defaultPair').click();f('savePair').click()
 assert page.evaluate('state.params')=='bolvan off none 1024-65535 1024-65535 - - -'
 f('schedule').select_option('notify')
 assert page.evaluate('state.schedule')=='notify'
 for w in [360,410,820]:
  page.set_viewport_size({'width':w,'height':800})
  assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
 assert not errors, errors
 print('UI OK')
 b.close()
