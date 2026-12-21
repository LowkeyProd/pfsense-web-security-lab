// Functional browser test of the dedicated lab endpoint. Uses an isolated F: profile.
const fs=require('node:fs');
const path=require('node:path');
const {spawn}=require('node:child_process');
const root=path.resolve(__dirname,'..');
const mode=process.argv[2];
if(!['baseline','blocking'].includes(mode))throw new Error('Choose baseline or blocking');
let wanIp=process.argv[3]||null;
if(!wanIp){
  try{
    const state=JSON.parse(fs.readFileSync(path.join(root,'configs','lab-state.json'),'utf8').replace(/^\uFEFF/,''));
    if(state.wan)wanIp=state.wan;
  }catch{}
}
if(!wanIp)wanIp='192.168.190.138';
const output=path.join(root,'evidence','browser-xss');
const profile=path.join(root,'tmp','chrome-xss-'+mode+'-'+Date.now());
fs.mkdirSync(output,{recursive:true});fs.mkdirSync(profile,{recursive:true});
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
async function main(){
  const child=spawn('C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',[
    '--headless','--remote-debugging-address=127.0.0.1','--remote-debugging-port=0',
    '--user-data-dir='+profile,'--no-first-run','--no-default-browser-check','--window-size=1100,700','about:blank'
  ],{windowsHide:true,stdio:'ignore',env:{...process.env,TEMP:path.join(root,'tmp'),TMP:path.join(root,'tmp')}});
  let ws;
  try{
    const portFile=path.join(profile,'DevToolsActivePort');
    for(let i=0;i<100&&!fs.existsSync(portFile);i++)await sleep(100);
    if(!fs.existsSync(portFile))throw new Error('Headless Chrome did not become ready');
    const port=Number(fs.readFileSync(portFile,'utf8').split('\n')[0]);
    const target=await (await fetch('http://127.0.0.1:'+port+'/json/new?about:blank',{method:'PUT'})).json();
    ws=new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true});});
    let id=0;
    const pending=new Map(),dialogs=[];
    let documentStatus=null;
    const send=(method,params={})=>new Promise((resolve,reject)=>{
      const requestId=++id;
      const timer=setTimeout(()=>{pending.delete(requestId);reject(new Error('CDP timeout: '+method));},20000);
      pending.set(requestId,{resolve,reject,timer});ws.send(JSON.stringify({id:requestId,method,params}));
    });
    ws.addEventListener('message',event=>{
      const message=JSON.parse(String(event.data));
      if(message.id&&pending.has(message.id)){
        const request=pending.get(message.id);clearTimeout(request.timer);pending.delete(message.id);
        message.error?request.reject(new Error(message.error.message)):request.resolve(message.result);return;
      }
      if(message.method==='Page.javascriptDialogOpening'){
        dialogs.push({type:message.params.type,message:message.params.message,url:message.params.url});
        send('Page.handleJavaScriptDialog',{accept:true}).catch(()=>{});
      }
      if(message.method==='Network.responseReceived'&&message.params.type==='Document')documentStatus=message.params.response.status;
    });
    await send('Page.enable');await send('Runtime.enable');await send('Network.enable');
    const version=await send('Browser.getVersion');
    const payload='<script>document.body.insertAdjacentHTML("afterbegin","<h1>LAB-XSS executed</h1>");alert("LAB-XSS")</script>';
    const url='http://'+wanIp+'/xss?q='+encodeURIComponent(payload);
    const nav=await send('Page.navigate',{url});if(nav.errorText)throw new Error(nav.errorText);
    let ready=false;
    for(let i=0;i<100;i++){
      const result=await send('Runtime.evaluate',{expression:'document.readyState === "complete" && location.href === '+JSON.stringify(url),returnByValue:true});
      if(result.result.value){ready=true;break;}await sleep(100);
    }
    if(!ready)throw new Error('Lab page did not finish loading');
    const body=await send('Runtime.evaluate',{expression:'document.body.innerText',returnByValue:true});
    const screenshot=await send('Page.captureScreenshot',{format:'png',captureBeyondViewport:false});
    fs.writeFileSync(path.join(output,mode+'.png'),Buffer.from(screenshot.data,'base64'));
    const result={mode,browser:version.product,url,status:documentStatus,dialogs,bodyText:body.result.value,profile,
      passed:mode==='baseline'?documentStatus===200&&dialogs.some(d=>d.message==='LAB-XSS')&&body.result.value.includes('LAB-XSS executed'):documentStatus===403&&dialogs.length===0};
    fs.writeFileSync(path.join(output,mode+'.json'),JSON.stringify(result,null,2));
    console.log(JSON.stringify(result,null,2));
    if(!result.passed)throw new Error('Browser XSS verification failed');
    try{await send('Browser.close');}catch{}
  }finally{
    if(ws)ws.close();
    if(child.exitCode===null)child.kill();
    await sleep(300);
    for(let i=0;i<5;i++){
      try{fs.rmSync(profile,{recursive:true,force:true});break;}catch{await sleep(300);}
    }
  }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
