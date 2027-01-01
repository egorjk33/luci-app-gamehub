"""Optional smoke test, Chromium and Python Playwright."""
import shutil
from pathlib import Path
from playwright.sync_api import sync_playwright
with sync_playwright() as ctx:
    b=ctx.chromium.launch(executable_path=shutil.which('chromium'))
    page=b.new_page(viewport={'width':950,'height':780})
    page.set_content('<meta charset="utf-8"><style>body{font:15px system-ui;padding:20px;background:#fafafa;color:#223348}</style>')
    page.evaluate(r"""async (src)=>{
        window.E=(t,a,children)=>{let e=document.createElement(t);Object.entries(a).forEach(([k,v])=>e.setAttribute(k,v)); if(children)e.append(...(Array.isArray(children)?children:[children]));return e;};
        window.view={extend:v=>v};window.L={url:path=>'/'+path};window.poll={add:f=>window.update=f};
        window.sample={running:false,state:'idle',rows:''};
        window.rpc={declare:({method})=>async ()=>{if(method==='status')return sample;window.lastAction=method;return {result:'ok'};}};
        let app=Function(src)();document.body.appendChild(app.render(await app.load()));
    }""", Path(__file__).with_name('view.js').read_text())
    page.click('[data-key=full]')
    assert page.evaluate('lastAction')=='full'
    page.evaluate("sample={running:true,state:'running 1 27 general general',rows:'direct curl-28 120'}")
    page.wait_for_selector('[data-key=full]:disabled')
    page.click('[data-key=cancel]')
    assert page.evaluate('lastAction')=='cancel'
    page.evaluate(r"sample={running:false,state:'done 4 4 end alt11',rows:'direct curl-28 120\nalt11 100 82\ngeneral 110 unverified\nend curl-28 66'}")
    page.wait_for_selector('[data-key=quick]:enabled')
    assert page.locator('[data-key=summary]').text_content().endswith('ALT11')
    assert 'Нет подтверждения' in page.locator('tbody').inner_text()
    assert page.locator('[data-key=cancel]').is_disabled()
    page.set_viewport_size({'width':380,'height':720})
    assert page.evaluate("document.body.scrollWidth<=window.innerWidth")
    b.close()
print('Strategy Test: desktop, mobile, start, cancel and partial results OK')
