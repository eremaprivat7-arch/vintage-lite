import {adapter} from './local.mjs'
import worker from './worker.mjs'
import assert from 'node:assert/strict'
import {mkdtempSync,rmSync,writeFileSync,mkdirSync,readFileSync,existsSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {createHash,randomUUID,generateKeyPairSync,verify} from 'node:crypto'
const dir=mkdtempSync(join(tmpdir(),'vl-test-')),password=randomUUID(),env=adapter(dir,password)
let cookie='',rev=0
const origin='https://example.org'
async function call(path,x,status=200,raw){
 const body=raw??(x?JSON.stringify({rev,...x}):undefined)
 const r=await worker.fetch(new Request(origin+'/api/'+path,{method:x?'POST':'GET',headers:{cookie,origin,'X-Panel':'1','content-length':String(Buffer.byteLength(body||''))},body}),env)
 if(r.headers.has('set-cookie'))cookie=r.headers.get('set-cookie').split(';')[0]
 const result=path.startsWith('file?')?await r.text():await r.json()
 assert.equal(r.status,status,path+' '+JSON.stringify(result))
 rev=result.rev??rev
 return result
}
const upload=(name,bytes,replace='',status=200,sha=createHash('sha256').update(bytes).digest('hex'))=>call('upload?'+new URLSearchParams({name,sha,rev,replace}),{},status,bytes)

const {privateKey,publicKey}=generateKeyPairSync('ed25519')
const get=path=>worker.fetch(new Request(origin+'/api/app/'+path),env)
async function manifest(){
 const response=await get('manifest')
 assert.equal(response.status,200)
 const m=await response.json()
 const valid=p=>verify(null,Buffer.from(p),publicKey,Buffer.from(m.signature,'base64'))
 assert(valid(m.payload))
 assert(!valid(m.payload+' '))
 assert.deepEqual(m.assets,JSON.parse(m.payload).assets)
 assert.equal(m.revision,JSON.parse(m.payload).revision)
 assert.equal(m.version,JSON.parse(m.payload).version)
 return m
}
try {
 assert.equal((await get('manifest')).status,204)
 await call('state',null,401)
 await call('login',{password})
 await call('new',{})
 await call('save',{version:'1',notes:'first',rev:0},409)
 await upload('a.json','{}','',400,'bad')
 for (const [n,b] of [['../a.json','{}'],['a.json','bad'],['a.zip','{}'],['test.png','bad'],['en.strings.json','{"test":"%@"}']]) await upload(n,b,'',400)
 await upload('ui.json','{"title":"Hello"}')
 await upload('en.strings.json','{"common.close":"Close window"}')
 const hash=(await call('state')).draft.files[0].sha
 assert.equal((await get('file/'+hash)).status,404)
 const first={version:'winter',notes:'first'}
 await call('publish',first,503)
 env.RESOURCE_SIGNING_PKCS8=privateKey.export({format:'der',type:'pkcs8'}).toString('base64')
 await call('publish',first)
 const a=await manifest()
 assert.equal(a.assets.length,2)
 assert.equal(await (await get('file/'+hash)).text(),'{"title":"Hello"}')
 if(process.env.FIXTURE_DIR){
  const dir=process.env.FIXTURE_DIR
  mkdirSync(dir,{recursive:true})
  writeFileSync(join(dir,'manifest'),JSON.stringify(a))
  writeFileSync(join(dir,'public'),publicKey.export({format:'der',type:'spki'}).subarray(-32))
  for(const asset of a.assets)writeFileSync(join(dir,asset.sha),Buffer.from(await (await get('file/'+asset.sha)).arrayBuffer()))
 }
 await call('new',{})
 await upload('ui.json','{"banner":"missing.png"}','ui.json')
 await call('publish',{version:'2',notes:''},400)
 await upload('ui.json','{"title":"Changed"}','ui.json')
 await call('remove',{names:['en.strings.json']},400)
 await call('remove',{names:['en.strings.json'],confirm:true})
 assert.deepEqual(await manifest(),a)
 await call('publish',first,400)
 await call('publish',{version:'2',notes:''})
 assert.equal((await get('file/'+hash)).status,404)
 assert.equal(await call('file?id=1&name=ui.json'),'{"title":"Hello"}')
 assert.equal(await call('file?id=2&name=ui.json'),'{"title":"Changed"}')
 const b=await manifest()
 assert.equal(b.assets.length,1)
 await call('restore',{id:1})
 const c=await manifest()
 if(process.env.FIXTURE_DIR)writeFileSync(join(process.env.FIXTURE_DIR,'restored'),JSON.stringify(c))
 assert(c.revision>b.revision && b.revision>a.revision)
 assert.deepEqual(c.assets,a.assets)
 assert.equal((await call('state')).history.length,3)
 await call('new',{})
 await call('remove',{names:c.assets.map(f=>f.name),confirm:true})
 await call('publish',{version:'defaults',notes:''})
 assert.deepEqual((await manifest()).assets,[])
 const app = process.env.RESOURCE_APP || '../ThreeOneOSSix'
 if (existsSync(join(app,'Sounds/button-tap.m4a'))) {
  await call('new',{})
  const png=readFileSync(join(app,'Assets.xcassets/VintageAnime.imageset/VintageAnime.png'))
  const jpg=readFileSync(join(app,'Assets.xcassets/VintageLogo.imageset/VintageLogo.jpg'))
  const m4a=readFileSync(join(app,'Sounds/button-tap.m4a'))
  await upload('winter.png',png)
  await upload('brand.jpg',jpg)
  await upload('touch.m4a',m4a)
  await upload('ui.json',JSON.stringify({banner:'winter.png',logo:'brand.jpg',tap:'touch.m4a'}))
  const media={version:'media',notes:'Test bundled assets'}
  const head=env.FILES.head
  env.FILES.head=async()=>null
  await call('publish',media,409)
  assert.deepEqual((await manifest()).assets,[])
  env.FILES.head=head
  await call('publish',media)
  const live=await manifest()
  assert.deepEqual(live.assets.map(x=>x.kind),['image','image','sound','json'])
  for (const a of live.assets) {
   const response=await get('file/'+a.sha)
   const bytes=Buffer.from(await response.arrayBuffer())
   assert.equal(bytes.length,a.size)
   assert.equal(createHash('sha256').update(bytes).digest('hex'),a.sha)
  }
  console.log('PASS packaged PNG, JPEG, M4A, UI config, R2 outage, download verification')
 } else if(process.env.CI) throw Error('Missing bundled resource fixtures')
 const legacy = [{name:'old.json',size:2,sha:hash}]
 const previous=await call('state')
 env.DB.prepare('UPDATE panel SET rev=rev+1,publish=? WHERE id=1').bind(JSON.stringify({version:'old',files:legacy,created:Date.now()})).run()
 assert.equal((await get('manifest')).status,204)
 const old=await call('state')
 assert(old.rev>previous.rev)
 assert.deepEqual(old.live.files,legacy)
 await call('new',{})
 await upload('new.json','{}')
 await call('publish',{version:'after-upgrade',notes:''})
 assert.deepEqual((await manifest()).assets.map(f=>f.name),['new.json'])
 assert.equal((await get('file/'+hash)).status,404)
 console.log('PASS legacy archive stays private')
 await call('logout',{})
 await call('state',null,401)
 console.log('PASS auth, conflicts, invalid files, draft isolation, SHA-256, Ed25519, replace, delete, publish, restore, defaults')
}finally{env.close();rmSync(dir,{recursive:true})}
