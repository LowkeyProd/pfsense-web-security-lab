// Local bridge to the serial port of the dedicated FreeBSD/pfSense lab guest.
const net = require('node:net');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { StringDecoder } = require('node:string_decoder');
const root = path.resolve(__dirname, '..');
const token = crypto.randomBytes(24).toString('hex');
let connected = false, serial, raw = '', lastError = '';
function connect() {
  const decoder = new StringDecoder('utf8');
  let queryTail='';
  serial = net.createConnection('\\\\.\\pipe\\websec-pfsense-console');
  serial.on('connect', () => { connected = true; lastError = ''; });
  serial.on('data', b => {
    const s = decoder.write(b);
    const queries=queryTail+s;
    if(queries.includes('\x1b[6n'))serial.write('\x1b[24;80R');
    if(queries.includes('\x1b[18t'))serial.write('\x1b[8;24;80t');
    queryTail=queries.slice(-3);
    raw = (raw + s).slice(-160000);
    fs.appendFileSync(path.join(root, 'evidence', 'pfsense-serial.log'), b);
  });
  serial.on('error', e => { lastError = e.message; });
  serial.on('close', () => { connected = false; setTimeout(connect, 1000); });
}
connect();
const server = http.createServer((req, res) => {
  if (req.headers.authorization !== 'Bearer ' + token) {
    res.writeHead(403); res.end(); return;
  }
  if (req.method === 'GET') {
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({connected, error:lastError, raw}));
    return;
  }
  if (req.method === 'POST') {
    let body = '';
    req.on('data', b => { body += b; });
    req.on('end', () => {
      try {
        const data = JSON.parse(body);
        if (data.clear) raw = '';
        if (data.text && connected) serial.write(data.text);
        res.end(JSON.stringify({connected}));
      } catch(e) { res.writeHead(400); res.end(e.message); }
    });
    return;
  }
  res.writeHead(405); res.end();
});
server.listen(0, '127.0.0.1', () => {
  fs.writeFileSync(path.join(root, 'configs', 'serial-credentials.json'), JSON.stringify({port:server.address().port,token}));
  console.log('Local pfSense guest serial console bridge ready.');
});
