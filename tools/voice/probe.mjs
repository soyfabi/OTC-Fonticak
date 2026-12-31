import {spawn} from 'node:child_process';
import {createHmac, randomBytes} from 'node:crypto';
import {once} from 'node:events';
import {setTimeout as wait} from 'node:timers/promises';
import {resolve} from 'node:path';
import {readFileSync, rmSync} from 'node:fs';

// Isolated loopback SFU. The signing material lives only in this harness and its server.
const manual = process.argv.includes('--manual');
const cwd = resolve(manual ? 'build/voice/manual' : 'build/voice/probe');
const secret = randomBytes(36).toString('hex');
const key = randomBytes(10).toString('hex');
const config = JSON.stringify({port:17880,bind_addresses:['127.0.0.1'],
  rtc:{node_ip:'127.0.0.1',tcp_port:17881,udp_port:17882, use_external_ip:false,enable_loopback_candidate:true},
  keys:{[key]:secret}});
const encode = obj => Buffer.from(JSON.stringify(obj)).toString('base64url');
function ticket(sub) {
  const now = Math.floor(Date.now()/1000);
  const data = encode({alg:'HS256',typ:'JWT'})+'.'+encode({iss:key,sub,nbf:now-5,exp:now+(manual?900:150),
    video:{roomJoin:true,room:'voice-test',canPublish:true,canPublishSources:['microphone'],canSubscribe:true,canPublishData:false}});
  return data+'.'+createHmac('sha256',secret).update(data).digest('base64url');
}
async function server(){
  const child=spawn(resolve('build/voice/livekit/livekit-server.exe'),[],{cwd,windowsHide:true,
    env:{...process.env,LIVEKIT_CONFIG:config},stdio:['ignore','ignore','pipe']});
  child.stderr.on('data', b=>{if(/failed|invalid|unmarshal/i.test(b.toString()))
    console.error('Local SFU reported a configuration or transport error')});
  await wait(1300);
  if(child.exitCode!==null) throw Error('Local SFU failed');
  return child;
}
const children=[];
let sfu=await server();
try {
  const runs=['alice','bob'].map((name,i)=>{
    const log=resolve(cwd,name+'.txt');
    rmSync(log,{force:true});
    const child=spawn(resolve(cwd,'otclient_dx_x64_voice.exe'),manual?[]:['--voice-probe'],{cwd,windowsHide:!manual,
      env:{...process.env,APPDATA:resolve(cwd,name),FONTICAK_VOICE_TOKEN:ticket(name),FONTICAK_VOICE_URL:'ws://127.0.0.1:17880',
        VOICE_TEST_PEER:i?'alice':'bob',VOICE_TEST_LOG:log},stdio:'ignore'});
    children.push(child);
    return once(child,'exit').then(([code])=>{console.log(name,code);return code});
  });
  if(manual) {
    console.log('Prueba local de 15 minutos. Usa auriculares, alterna ventanas y manten Insert para hablar. Cierra ambas al terminar.');
    await Promise.all(runs);
  } else {
  await wait(5500);
  if(children.some(p=>p.exitCode!==null)) throw Error('Early client exit');
  await wait(12500);
  sfu.kill();
  await wait(3000);
  sfu=await server();
  const results=await Promise.race([Promise.all(runs),wait(39000,[],{ref:false})]);
  if(results.length!==2 || results.some(x=>x!==0)) throw Error('Probe failed');
  for(const name of ['alice','bob']){
    const rows=readFileSync(resolve(cwd,name+'.txt'),'utf8').trim().split(/\r?\n/).map(x=>x.split(' ').map(Number));
    const delta=(a,b)=>rows[b][3]-rows[a][3];
    console.log(name,'frames before / muted / after:',delta(5,8),delta(11,13),delta(42,49));
    if(delta(5,8)<20 || delta(11,13)>0 || delta(28,30)>0 || delta(42,49)<20) throw Error('Audio gating/recovery failed');
  }
  }
} finally {
  sfu.kill();
  for(const child of children) if(child.exitCode===null) child.kill();
}
