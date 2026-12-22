// Runs only against a fresh local Wrangler data directory, with disposable secrets.
import assert from 'node:assert/strict'
import {randomUUID,generateKeyPairSync,createHash,verify} from 'node:crypto'
import {spawn,execFileSync} from 'node:child_process'
import {writeFileSync,unlinkSync} from 'node:fs'
import {setTimeout as wait} from 'node:timers/promises'

const origin='http://127.0.0.1:8917'
const wrangler='node_modules/wrangler/bin/wrangler.js'
const password=randomUUID()
const {publicKey,privateKey}=generateKeyPairSync('ed25519')
const local=['--local','--persist-to',process.env.RUNNER_TEMP+'/vintage-test-'+randomUUID()]
assert(process.env.RUNNER_TEMP && process.env.GITHUB_ACTIONS==='true')
execFileSync(process.execPath,[wrangler,'d1','execute','vintage-files',...local,'--file','migrations/0001_files.sql'],{stdio:'inherit'})
const secret=privateKey.export({format:'der',type:'pkcs8'}).toString('base64')
writeFileSync('.dev.vars','ADMIN_PASSWORD="'+password+'"\nRESOURCE_SIGNING_PKCS8="'+secret+'"\n',{flag:'wx',mode:0o600})
const child=spawn(process.execPath,[wrangler,'dev',...local,'--ip','127.0.0.1','--port','8917'],{stdio:['ignore','inherit','inherit']})
try {
 let ready=false
 for(let i=0;i<60;i++) {
  if(child.exitCode!==null)throw Error('Worker exited')
  try {
   const response=await fetch(origin)
   if(response.ok && (await response.text()).includes('Встроенные ресурсы')){ ready=true; break }
  }catch{}
  await wait(500)
 }
 assert(ready,'Admin UI did not start')
 let cookie='',rev=0
 async function call(path,arg) {
  const raw=Buffer.isBuffer(arg)
  const r=await fetch(origin+'/api/'+path,{method:arg?'POST':'GET',headers:{origin,cookie,'X-Panel':'1'},body:raw?arg:arg?JSON.stringify({rev,...arg}):undefined})
  if(!r.ok)throw Error(path+' '+r.status+' '+await r.text())
  if(r.headers.has('set-cookie'))cookie=r.headers.get('set-cookie').split(';')[0]
  if(path.startsWith('app/file'))return Buffer.from(await r.arrayBuffer())
  if(r.status===204)return null
  const obj=await r.json()
  rev=obj.rev??rev
  return obj
 }
 assert.equal(await call('app/manifest'),null)
 await call('login',{password})
 await call('new',{})
 const b=Buffer.from('{"subtitle":"Winter"}'),sha=createHash('sha256').update(b).digest('hex')
 await call('upload?name=ui.json&sha='+sha+'&rev='+rev,b)
 await call('publish',{version:'Winter',notes:''})
 cookie=''
 const m=await call('app/manifest')
 assert(verify(null,Buffer.from(m.payload),publicKey,Buffer.from(m.signature,'base64')))
 assert.deepEqual(await call('app/file/'+sha),b)
 console.log('PASS workerd, assets, local D1 and R2, Ed25519 publish, anonymous file verification')
} finally {
 child.kill('SIGTERM')
 unlinkSync('.dev.vars')
}
