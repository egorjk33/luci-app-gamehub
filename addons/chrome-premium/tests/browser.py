import http.server
import json
import os
import pathlib
import shutil
import socketserver
import struct
import tempfile
import threading

from playwright.sync_api import sync_playwright

seen = []
routes = []


class Proxy(socketserver.StreamRequestHandler):
    def handle(self):
        self.request.settimeout(4)
        h = self.rfile.read(2)
        if len(h) < 2:
            return
        self.rfile.read(h[1])
        self.wfile.write(bytes([5, 0]))
        h = self.rfile.read(4)
        if len(h) != 4 or h[3] != 3:
            return
        name = self.rfile.read(self.rfile.read(1)[0]).decode("ascii")
        port = struct.unpack("!H", self.rfile.read(2))[0]
        if name != "browser-test.invalid" or port != 80:
            self.wfile.write(bytes([5, 4, 0, 1, 0, 0, 0, 0, 0, 0]))
            return
        seen.append(name)
        routes.append(self.server.server_address)
        self.wfile.write(bytes([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]))
        if self.rfile.readline():
            while self.rfile.readline() not in [b"\r\n", b""]:
                pass
            self.wfile.write(
                b"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\nContent-Length: 8\r\n\r\npz-route"
            )


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True

    def handle_error(self, *a):
        pass


router = Server(("127.0.0.2", 0), Proxy)
threading.Thread(target=router.serve_forever, daemon=True).start()
s = Server(("127.0.0.1", 0), Proxy)
threading.Thread(target=s.serve_forever, daemon=True).start()


class Discovery(http.server.BaseHTTPRequestHandler):
    value = s.server_address[1]

    def do_GET(self):
        assert self.path == "/api/v1/ping"
        body = json.dumps({"status": "ok", "proxyPort": self.value}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


api = http.server.ThreadingHTTPServer(("127.0.0.1", 49490), Discovery)
threading.Thread(target=api.serve_forever, daemon=True).start()

with tempfile.TemporaryDirectory() as work, sync_playwright() as pw:
    root = pathlib.Path(work)
    ext = root / "extension"
    shutil.copytree(pathlib.Path(__file__).resolve().parents[1] / "extension", ext)

    worker = ext / "worker.js"
    assert "const ROUTER = '192.168.1.1';" in worker.read_text()
    worker.write_text(
        worker.read_text().replace("const ROUTER_PORT = 17891;",f"const ROUTER_PORT = {router.server_address[1]};").replace(
            "const ROUTER = '192.168.1.1';", "const ROUTER = '127.0.0.2';"
        )
    )

    def launch(i):
        ctx = pw.chromium.launch_persistent_context(
            str(root / f"user{i}"),
            channel="chromium",
            headless=True,
            args=[
                f"--disable-extensions-except={ext}",
                f"--load-extension={ext}",
                "--no-first-run",
                "--disable-background-networking",
                "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE 127.0.0.2",
            ],
            ignore_default_args=["--disable-extensions"],
            env={
                k: v for k, v in os.environ.items() if not k.lower().endswith("_proxy")
            },
        )
        w = (
            ctx.service_workers[0]
            if ctx.service_workers
            else ctx.wait_for_event("serviceworker", timeout=8000)
        )
        page = ctx.new_page()
        page.goto("chrome-extension://" + w.url.split("/")[2] + "/popup.html")
        page.wait_for_selector("#switch:enabled", timeout=6000)
        return ctx, page, w

    def verify(browser, on):
        ctx, page, w = browser
        page.reload()
        page.wait_for_selector("#switch:enabled", timeout=6000)
        status = page.locator("#status").inner_text()
        assert (
            page.locator("#switch").get_attribute("aria-checked") == str(on).lower()
        ), status
        cfg = w.evaluate("async()=>chrome.proxy.settings.get({incognito:false})")
        assert (cfg["levelOfControl"] == "controlled_by_this_extension") == on, cfg
        if on:
            assert (
                w.evaluate(
                    "async()=>(await chrome.privacy.network.webRTCIPHandlingPolicy.get({incognito:false})).value"
                )
                == "disable_non_proxied_udp"
            )
        count = len(seen)
        tab = ctx.new_page()
        ok = False
        try:
            tab.goto("http://browser-test.invalid/", timeout=5000)
            ok = tab.locator("body").text_content() == "pz-route"
        except Exception:
            if on:
                raise
        tab.close()
        assert ok == on and (len(seen) > count) == on, (status, cfg, len(seen), count)
        print(status, "OK", flush=True)

    def switch(browser):
        page = browser[1]
        page.locator("#switch").click()
        page.wait_for_selector("#switch:enabled", timeout=5000)
        if page.locator("#error").is_visible():
            raise RuntimeError(page.locator("body").inner_text())

    profiles = [launch(i) for i in range(5)]
    profiles[3][1].locator("#app").click()
    profiles[3][1].wait_for_selector("#app[aria-pressed=true]")
    for i, b in enumerate(profiles):
        if i in (0, 3):
            switch(b)
    for i, b in enumerate(profiles):
        verify(b, i in (0, 3))
        if i == 0:
            assert (
                routes[-1] == router.server_address
                and b[1].locator("#app").is_disabled()
            )
            assert not b[2].evaluate(
                "async()=>!!await chrome.alarms.get('amnezia-local')"
            )
        if i == 3:
            assert routes[-1] == s.server_address
        if i < 2 and os.getenv("SNAPS"):
            b[1].locator("body").screenshot(path=os.environ["SNAPS"] + f"/{i}.png")
    b = profiles[3]
    _, page, w = b
    # Change the API reply. The existing profile must follow the updated port.
    alt = Server(("127.0.0.1", 0), Proxy)
    threading.Thread(target=alt.serve_forever, daemon=True).start()
    Discovery.value = alt.server_address[1]
    verify(b, True)
    current = "async()=>(await chrome.proxy.settings.get({incognito:false})).value.rules.singleProxy"
    assert w.evaluate(current)["port"] == Discovery.value
    # Invalid discovery never authorizes a remote proxy or switches to direct.
    Discovery.value = 70000
    page.reload()
    page.wait_for_selector("#switch:enabled")
    assert w.evaluate(current)["port"] == 1
    assert page.locator("#error").is_visible()
    print("Bad API reply blocked")
    page.locator("summary").click()
    page.locator("#number").fill(str(s.server_address[1]))
    page.locator("button[type=submit]").click()
    page.wait_for_selector("details:not([open])")
    verify(b, True)
    assert w.evaluate(current)["port"] == s.server_address[1]
    Discovery.value = alt.server_address[1]
    page.locator("summary").click()
    page.locator("#auto").click()
    page.wait_for_selector("details:not([open])")
    verify(b, True)
    assert w.evaluate(current)["port"] == Discovery.value
    print("Auto port update, manual override OK")
    # Exercise the extension in a real Chrome profile, with a private mock LuCI page.
    ctx, page, _ = profiles[0]
    home = "http://192.168.1.1/cgi-bin/luci/admin/services/gamehub"
    hub = ctx.new_page()
    hub.route("http://192.168.1.1/**",lambda r:r.fulfill(content_type="text/html",body='<div id="gh"></div>'))
    hub.goto(home)
    page.locator("#refresh").click()
    page.locator("#result").filter(has_text="LuCI").wait_for(timeout=7000)
    hub.evaluate("""()=>{
      window.calls=[];
      window.sc={ssid:'Home_VPN',result:'ok'};
      window.d={active:'DE',linked:true,connected:true,busy:false,
        list:[{code:'DE',proto:'awg'},{code:'FI',proto:'awg'},{code:'XY',proto:''},{code:'BAD',proto:'awg'}]};
      window.L={hasViewPermission:()=>true,require:async name=>{
        if(name!=='rpc')throw Error(name);
        return {declare:({object,method,params})=>async(...args)=>{
          if(object!=='gamehubwifi')throw Error(object);
          if(method==='scope')return sc;
          if(method==='premium')return d;
          if(method==='manage'){
            calls.push([params,args]);
            d.busy=true;
            setTimeout(()=>{d.active=args[2];d.busy=false;d.result='selected'},300);
            return {result:'ok'};
          }
          throw Error(method);
        }}
      }};
    }""")
    page.locator("#refresh").click()
    page.wait_for_selector("#country:enabled",timeout=4000)
    assert page.locator("#country option").count()==2
    assert page.locator("#country").input_value()=="DE"
    assert page.locator("#apply").is_disabled()
    if os.environ.get("SNAPS"):
        page.locator("body").screenshot(path=os.path.join(os.environ["SNAPS"],"geo.png"))
    page.select_option("#country","FI")
    page.locator("#apply").click()
    page.locator("#result").filter(has_text="Финляндия · VPN").wait_for(timeout=7000)
    assert hub.evaluate("calls")==[[["ssid","op","country","key"],["Home_VPN","select","FI",""]]]
    assert page.locator("#switch").get_attribute("aria-checked")=="true"
    assert profiles[3][1].locator("#geo").is_hidden()
    hub.evaluate("sc.ssid='Home'")
    page.select_option("#country","DE")
    page.locator("#apply").click()
    page.locator("#result").filter(has_text="привязку").wait_for(timeout=7000)
    assert hub.evaluate("calls.length")==1
    hub.evaluate("sc.ssid='Home_VPN';d.busy=true")
    page.locator("#refresh").click()
    page.locator("#result").filter(has_text="обновляет").wait_for(timeout=4000)
    assert page.locator("#apply").is_disabled()
    hub.evaluate("d.busy=false;d.linked=false")
    page.locator("#refresh").click()
    page.locator("#result").filter(has_text="подписку").wait_for(timeout=4000)
    assert page.locator("#locations").is_hidden()
    assert hub.evaluate("calls.length")==1
    hub.close()
    print("Router selector, login, scope, shared geo and app isolation OK",flush=True)
    switch(profiles[0])
    verify(profiles[0], False)
    verify(profiles[3], True)
    for b in profiles:
        b[0].close()
    for i in (0, 3):
        b = launch(i)
        verify(b, i == 3)
        b[0].close()

    api.shutdown()
    api.server_close()
    # No discovery service running. Router source survives browser restart.
    b = launch(0)
    switch(b)
    verify(b, True)
    assert routes[-1] == router.server_address
    b[0].close()
    b = launch(0)
    verify(b, True)
    assert routes[-1] == router.server_address
    switch(b)
    verify(b, False)
    b[0].close()
    print("Router profile works with desktop app down, including restart")
    b = launch(3)
    b[1].reload()
    b[1].wait_for_selector("#switch:enabled")
    assert b[2].evaluate(current)["port"] == 1
    print("Offline after restart blocked")
    switch(b)
    verify(b, False)
    b[0].close()
    for server in (s, alt, router):
        server.shutdown()
        server.server_close()
    print("5 profiles, independent proxy, remote DNS, restart OK")
