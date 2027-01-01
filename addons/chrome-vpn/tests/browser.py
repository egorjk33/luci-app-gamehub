import pathlib
import shlex
import shutil
import socketserver
import struct
import tempfile
import threading

from playwright.sync_api import sync_playwright

seen = []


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


s = Server(("127.0.0.1", 0), Proxy)
threading.Thread(target=s.serve_forever, daemon=True).start()
import os

with tempfile.TemporaryDirectory() as work, sync_playwright() as pw:
    root = pathlib.Path(work)
    ext = root / "extension"
    shutil.copytree(pathlib.Path(__file__).resolve().parents[1] / "extension", ext)
    worker = ext / "worker.js"
    worker.write_text(
        worker.read_text()
        .replace("192.168.1.1", "127.0.0.1")
        .replace("17891", str(s.server_address[1]))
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
                "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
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
    for i, b in enumerate(profiles):
        if i in (0, 3):
            switch(b)
    for i, b in enumerate(profiles):
        verify(b, i in (0, 3))
        if i < 2 and os.getenv("SNAPS"):
            b[1].locator("body").screenshot(path=os.environ["SNAPS"] + f"/{i}.png")
    switch(profiles[0])
    verify(profiles[0], False)
    verify(profiles[3], True)
    for b in profiles:
        b[0].close()
    for i in (0, 3):
        b = launch(i)
        verify(b, i == 3)
        b[0].close()
    # Verify the separate desktop shortcut without the extension installed.
    template = (pathlib.Path(__file__).resolve().parents[1] / "setup.ps1").read_text()
    flags = template.split("$link.Arguments=$prefix+'")[1].split("'")[0]
    flags = flags.replace("192.168.1.1:17891", f"127.0.0.1:{s.server_address[1]}")
    flags = flags.replace("EXCLUDE 192.168.1.1", "EXCLUDE 127.0.0.1")
    b = pw.chromium.launch(channel="chromium", args=shlex.split(flags))
    tab = b.new_page()
    tab.goto("http://browser-test.invalid/", timeout=6000)
    assert tab.locator("body").text_content() == "pz-route"
    b.close()
    print("Shortcut flags OK")
    s.shutdown()
    s.server_close()
    print("5 profiles, independent proxy, remote DNS, restart OK")
