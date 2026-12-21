// Capture authenticated pfSense GUI screenshots into lab/evidence/pfsense-gui/.
// Credentials are read locally from configs/pfsense-credentials.json and never logged.
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const output = path.join(root, 'evidence', 'pfsense-gui');
const profile = path.join(root, 'tmp', 'chrome-gui-' + Date.now());
const statePath = path.join(root, 'configs', 'lab-state.json');
const credsPath = path.join(root, 'configs', 'pfsense-credentials.json');

const state = fs.existsSync(statePath)
  ? JSON.parse(fs.readFileSync(statePath, 'utf8').replace(/^\uFEFF/, ''))
  : {};
const host = state.management || '192.168.139.10';
const baseUrl = 'https://' + host;
const creds = JSON.parse(fs.readFileSync(credsPath, 'utf8').replace(/^\uFEFF/, ''));

const pages = [
  { file: '01-dashboard.png', urlPath: '/index.php', label: 'Dashboard' },
  { file: '02-interfaces.png', urlPath: '/interfaces_assign.php', label: 'Interface Assignments' },
  { file: '03-aliases.png', urlPath: '/firewall_aliases.php', label: 'Firewall Aliases' },
  { file: '04-rules-wan.png', urlPath: '/firewall_rules.php?if=wan', label: 'WAN Firewall Rules' },
  { file: '05-rules-lan.png', urlPath: '/firewall_rules.php?if=lan', label: 'LAN Firewall Rules' },
  { file: '06-rules-dmz.png', urlPath: '/firewall_rules.php?if=opt1', label: 'DMZ Firewall Rules' },
  { file: '07-nat-port-forward.png', urlPath: '/firewall_nat.php', label: 'NAT Port Forward' }
];

const sleep = ms => new Promise(r => setTimeout(r, ms));

async function main() {
  fs.mkdirSync(output, { recursive: true });
  fs.mkdirSync(profile, { recursive: true });

  const child = spawn('C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe', [
    '--headless=new',
    '--ignore-certificate-errors',
    '--remote-debugging-address=127.0.0.1',
    '--remote-debugging-port=0',
    '--user-data-dir=' + profile,
    '--no-first-run',
    '--no-default-browser-check',
    '--window-size=1440,950',
    'about:blank'
  ], {
    windowsHide: true,
    stdio: 'ignore',
    env: { ...process.env, TEMP: path.join(root, 'tmp'), TMP: path.join(root, 'tmp') }
  });

  let ws;
  try {
    const portFile = path.join(profile, 'DevToolsActivePort');
    for (let i = 0; i < 100 && !fs.existsSync(portFile); i++) await sleep(100);
    if (!fs.existsSync(portFile)) throw new Error('Headless Chrome did not become ready');
    const port = Number(fs.readFileSync(portFile, 'utf8').split('\n')[0]);
    const target = await (await fetch('http://127.0.0.1:' + port + '/json/new?about:blank', { method: 'PUT' })).json();
    ws = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => {
      ws.addEventListener('open', resolve, { once: true });
      ws.addEventListener('error', reject, { once: true });
    });

    let id = 0;
    const pending = new Map();
    const send = (method, params = {}) => new Promise((resolve, reject) => {
      const requestId = ++id;
      const timer = setTimeout(() => { pending.delete(requestId); reject(new Error('CDP timeout: ' + method)); }, 25000);
      pending.set(requestId, { resolve, reject, timer });
      ws.send(JSON.stringify({ id: requestId, method, params }));
    });
    ws.addEventListener('message', event => {
      const message = JSON.parse(String(event.data));
      if (message.id && pending.has(message.id)) {
        const req = pending.get(message.id);
        clearTimeout(req.timer);
        pending.delete(message.id);
        message.error ? req.reject(new Error(message.error.message)) : req.resolve(message.result);
      }
    });

    await send('Page.enable');
    await send('Runtime.enable');
    await send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 950, deviceScaleFactor: 1, mobile: false });

    const version = await send('Browser.getVersion');

    const waitReady = async (timeoutMs = 20000) => {
      const start = Date.now();
      while (Date.now() - start < timeoutMs) {
        try {
          const r = await send('Runtime.evaluate', { expression: 'document.readyState', returnByValue: true });
          if (r.result && r.result.value === 'complete') return true;
        } catch {}
        await sleep(200);
      }
      return false;
    };

    const navigateAndWait = async (url) => {
      const nav = await send('Page.navigate', { url });
      if (nav.errorText) throw new Error('Navigate failed: ' + url + ' -> ' + nav.errorText);
      await sleep(500);
      if (!(await waitReady(25000))) throw new Error('Timed out waiting for page: ' + url);
      await sleep(600);
    };

    // Log in
    await navigateAndWait(baseUrl + '/index.php');
    const hasLogin = await send('Runtime.evaluate', {
      expression: 'Boolean(document.querySelector("input[name=\\"usernamefld\\"]"))',
      returnByValue: true
    });
    if (hasLogin.result.value) {
      const submitExpr = `(function(){
        const u = document.querySelector('input[name="usernamefld"]');
        const p = document.querySelector('input[name="passwordfld"]');
        const btn = document.querySelector('input[name="login"], button[name="login"]');
        if (!u || !p) return 'missing-fields';
        u.value = 'admin';
        p.value = ${JSON.stringify(creds.admin_password)};
        if (btn) { btn.click(); return 'clicked'; }
        if (p.form) { p.form.submit(); return 'submitted'; }
        return 'no-submit';
      })()`;
      const submitRes = await send('Runtime.evaluate', { expression: submitExpr, returnByValue: true });
      if (!['clicked', 'submitted'].includes(submitRes.result.value)) {
        throw new Error('Could not submit login form: ' + submitRes.result.value);
      }
      // Wait for navigation away from login form
      let loggedIn = false;
      for (let i = 0; i < 60; i++) {
        await sleep(300);
        try {
          const check = await send('Runtime.evaluate', {
            expression: 'document.readyState === "complete" && !document.querySelector("input[name=\\"usernamefld\\"]") && document.body && document.body.innerText.length > 100',
            returnByValue: true
          });
          if (check.result && check.result.value) { loggedIn = true; break; }
        } catch {}
      }
      if (!loggedIn) throw new Error('pfSense GUI login did not complete');
      // Allow dashboard widgets to finish rendering
      await sleep(2500);
    }

    const manifest = {
      timestamp: new Date().toISOString(),
      browser: version.product,
      host,
      captures: []
    };

    for (const p of pages) {
      const fullUrl = baseUrl + p.urlPath;
      await navigateAndWait(fullUrl);
      if (p.file === '01-dashboard.png') await sleep(2000);

      const meta = await send('Runtime.evaluate', {
        expression: '({ title: document.title, href: location.href, hasLogin: Boolean(document.querySelector("input[name=\\"usernamefld\\"]")), scrollWidth: document.documentElement.scrollWidth, scrollHeight: document.documentElement.scrollHeight })',
        returnByValue: true
      });
      if (meta.result.value.hasLogin) throw new Error('Unexpected login screen on ' + p.urlPath);

      const shot = await send('Page.captureScreenshot', {
        format: 'png',
        captureBeyondViewport: true
      });
      const buf = Buffer.from(shot.data, 'base64');
      const outPath = path.join(output, p.file);
      fs.writeFileSync(outPath, buf);
      manifest.captures.push({
        file: p.file,
        label: p.label,
        urlPath: p.urlPath,
        title: meta.result.value.title,
        bytes: buf.length
      });
      console.log(`Captured ${p.file} (${buf.length} bytes) - ${meta.result.value.title}`);
    }

    fs.writeFileSync(path.join(output, 'manifest.json'), JSON.stringify(manifest, null, 2));
    try { await send('Browser.close'); } catch {}
  } finally {
    if (ws) ws.close();
    if (child.exitCode === null) child.kill();
    await sleep(300);
    for (let i = 0; i < 5; i++) {
      try { fs.rmSync(profile, { recursive: true, force: true }); break; } catch { await sleep(300); }
    }
  }
}

main().catch(e => { console.error(e.message); process.exitCode = 1; });
