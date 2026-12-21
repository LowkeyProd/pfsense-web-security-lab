// Administration of the dedicated, newly installed pfSense guest only.
const https = require('node:https');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const cookies = new Map();
const address = '192.168.139.10';
function request(urlPath, fields) {
  return new Promise((resolve,reject)=>{
    const body=fields ? new URLSearchParams(fields).toString() : null;
    const req=https.request({hostname:address,port:443,path:urlPath,method:body?'POST':'GET',rejectUnauthorized:false,
      headers:{Cookie:[...cookies].map(([k,v])=>k+'='+v).join('; '),...(body?{'Content-Type':'application/x-www-form-urlencoded','Content-Length':Buffer.byteLength(body)}:{})}},res=>{
      for(const c of res.headers['set-cookie']||[]){const pair=c.split(';')[0];const at=pair.indexOf('=');cookies.set(pair.slice(0,at),pair.slice(at+1));}
      let text='';res.setEncoding('utf8');res.on('data',s=>text+=s);res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,text}));
    });
    req.setTimeout(30000,()=>req.destroy(new Error('pfSense admin request timed out')));
    req.on('error',reject);if(body)req.write(body);req.end();
  });
}
function csrf(html){
  const input=html.match(/<input\b[^>]*name=["']__csrf_magic["'][^>]*>/i);
  const value=input?.[0].match(/value=["']([^"']*)["']/i)?.[1];
  if(!value)throw new Error('pfSense CSRF token not found');
  return value.replace(/&amp;/g,'&');
}
async function login(configured=false){
  const first=await request('/index.php');
  const password=configured?JSON.parse(fs.readFileSync(path.join(root,'configs','pfsense-credentials.json'),'utf8').replace(/^\uFEFF/,'' )).admin_password:'pfsense';
  const response=await request('/index.php',{__csrf_magic:csrf(first.text),usernamefld:'admin',passwordfld:password,login:'Sign In'});
  if(response.status!==302 && !/logout/i.test(response.text))throw new Error('pfSense admin login failed');
}
async function main(){
  const action=process.argv[2]||'inspect';
  const pagePath=process.argv[3]||'/diag_command.php';
  await login(process.argv.includes('--configured'));
  const page=await request(pagePath);
  if(page.status!==200 || /name=["']usernamefld["']/.test(page.text))throw new Error('Admin page not accessible after login');
  if(action==='inspect'){
    const fields=[];
    for(const m of page.text.matchAll(/<(input|textarea|button)\b([^>]*)>/gi)){
      const name=m[2].match(/name=["']([^"']+)/i)?.[1];
      if(!name || /csrf/i.test(name))continue;
      fields.push({tag:m[1],name,type:m[2].match(/type=["']([^"']+)/i)?.[1],value:m[2].match(/value=["']([^"']*)/i)?.[1]});
    }
    fs.writeFileSync(path.join(root,'tmp','pfsense-admin-page.html'),page.text);
    console.log(JSON.stringify({status:page.status,page:pagePath,fields},null,2));
    return;
  }
  if(action==='check'){
    const code='echo "WEBSEC_DIAGNOSTIC_OK\\n"; foreach(["local_user_set","config_set_path","write_config"] as $f){echo $f.":".(function_exists($f)?"yes":"no")."\\n";}';
    const result=await request('/diag_command.php',{__csrf_magic:csrf(page.text),txtPHPCommand:code,submit:'EXECPHP'});
    fs.writeFileSync(path.join(root,'tmp','pfsense-diagnostic-check.html'),result.text);
    const pre=[...result.text.matchAll(/<pre\b[^>]*>([\s\S]*?)<\/pre>/gi)].map(m=>m[1].replace(/<[^>]+>/g,'').replace(/&gt;/g,'>').replace(/&lt;/g,'<').replace(/&amp;/g,'&'));
    console.log(JSON.stringify({status:result.status,output:pre},null,2));
    return;
  }
  if(action==='apply'){
    const credentials=fs.readFileSync(path.join(root,'configs','pfsense-credentials.json'));
    const publicKey=fs.readFileSync(path.join(root,'configs','lab_admin_ed25519.pub'));
    const source=fs.readFileSync(path.join(root,'scripts','Configure-Firewall.php'),'utf8').replace(/^<\?php\s*/, '');
    const code="$credentials=json_decode(base64_decode('"+credentials.toString('base64')+"'),true);$publicKey=trim(base64_decode('"+publicKey.toString('base64')+"'));\n"+source;
    const result=await request('/diag_command.php',{__csrf_magic:csrf(page.text),txtPHPCommand:code,submit:'EXECPHP'});
    const output=[...result.text.matchAll(/<pre\b[^>]*>([\s\S]*?)<\/pre>/gi)].map(m=>m[1].replace(/<[^>]+>/g,'').replace(/&gt;/g,'>').replace(/&lt;/g,'<').replace(/&amp;/g,'&')).join('\n');
    fs.writeFileSync(path.join(root,'evidence','firewall-config-apply.txt'),output);
    console.log(JSON.stringify({status:result.status,output},null,2));
    if(!output.includes('Saved WebSec firewall configuration.'))throw new Error('Configuration did not report success');
    return;
  }
  if(action==='reload'){
    const command='/etc/rc.reload_all > /tmp/websec-reload.log 2>&1 &';
    const result=await request('/diag_command.php',{__csrf_magic:csrf(page.text),txtCommand:command,txtRecallBuffer:'',submit:'EXEC'});
    console.log(JSON.stringify({status:result.status,action:'Started pfSense rc.reload_all in background'}));
    return;
  }
  throw new Error('Unknown action');
}
if(require.main===module)main().catch(e=>{console.error(e.message);process.exitCode=1;});
module.exports={request,csrf,login,root};
