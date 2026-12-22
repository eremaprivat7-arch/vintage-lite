const enc = new TextEncoder()
const asBytes = s => Uint8Array.from(atob(s), c => c.charCodeAt(0))
function requireValue(ok, error, status=400) {
  if (!ok) throw Response.json({error}, {status})
}
export function classify(name, data) {
  requireValue(/^[A-Za-z0-9][A-Za-z0-9._-]{0,94}\.(json|png|jpe?g|m4a|mp3|wav)$/.test(name) && !name.includes('..'),
    'Используйте латиницу, цифры, точку, дефис или _ и расширение json, png, jpg, jpeg, m4a, mp3 или wav')
  const ext = name.split('.').pop()
  const bytes = new Uint8Array(data)
  if (ext === 'json') {
    requireValue(bytes.length <= 512*1024, 'JSON больше 512 КБ')
    let obj
    try { obj = JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes)) } catch {}
    requireValue(obj && typeof obj==='object' && !Array.isArray(obj),'Нужен объект JSON в UTF-8')
    if (name.endsWith('.strings.json')) {
      requireValue(/^(en|zh-Hans|vi)\.strings\.json$/.test(name) &&
        Object.entries(obj).every(([key,value])=>key.length>0 && typeof value==='string' && !value.includes('%')),
        'Локализация — словарь строк без форматных спецификаторов')
      return 'locale'
    }
    if (name==='ui.json') {
      requireValue(Object.entries(obj).every(([k,v])=>['title','subtitle','banner','logo','tap','success','restored'].includes(k) &&
        typeof v==='string' && v.trim() && v.length<=100),'Проверьте поля ui.json')
    }
    return 'json'
  }
  const tag=(start,length)=>String.fromCharCode(...bytes.slice(start,start+length))
  const valid = {
    png: tag(0,8)==='\x89PNG\r\n\x1a\n' && tag(12,4)==='IHDR',
    jpg: tag(0,3)==='\xff\xd8\xff', jpeg: tag(0,3)==='\xff\xd8\xff',
    m4a: tag(4,4)==='ftyp', wav: tag(0,4)==='RIFF' && tag(8,4)==='WAVE',
    mp3: tag(0,3)==='ID3' || (bytes[0]===255 && (bytes[1]&224)===224)
  }
  requireValue(valid[ext], 'Содержимое не соответствует расширению')
  return ['png','jpg','jpeg'].includes(ext)?'image':'sound'
}

// Old archive rows stay private. Only uploads checked by this Worker have a kind.
export function snapshot(row) {
  const stored=JSON.parse(row.files)
  return {...row,files:Array.isArray(stored)?stored:stored.items,signed:stored.signed??null}
}
export async function seal(env,pub,revision) {
  requireValue(env.RESOURCE_SIGNING_PKCS8,'Не настроена подпись ресурсов',503)
  const assets=pub.files.filter(f=>f.kind).map(({name,size,sha,kind,date})=>({name,size,sha,kind,date}))
  requireValue(assets.length<=40 && assets.reduce((n,f)=>n+f.size,0)<=64*1024*1024,'Максимум 40 ресурсов и 64 МБ')
  for(const f of assets) {
    const o=await env.FILES.head(f.sha)
    requireValue(o && o.size===f.size,'Файл отсутствует в R2 или изменён: '+f.name,409)
    if(f.name==='ui.json') {
      const ui=await (await env.FILES.get(f.sha)).json()
      for(const [field,kind] of Object.entries({banner:'image',logo:'image',tap:'sound',success:'sound',restored:'sound'})) {
        requireValue(!ui[field] || assets.some(a=>a.kind===kind&&a.name===ui[field]),'Нет файла для ui.json — '+field)
      }
    }
  }
  const payload=JSON.stringify({schema:1,app:'VintageLite.resources',revision,version:pub.version,assets})
  const key=await crypto.subtle.importKey('pkcs8',asBytes(env.RESOURCE_SIGNING_PKCS8.trim()),'Ed25519',false,['sign'])
  const signature=btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.sign('Ed25519',key,enc.encode(payload)))))
  // One compare-and-swap and the existing publish_snapshot trigger commit files and signature together.
  pub.files={items:pub.files,signed:{payload,signature}}
}
export async function serve(path,q,env) {
  const row=await q('SELECT r.files FROM panel p JOIN releases r ON r.id=p.live WHERE p.id=1').first()
  const signed=row && snapshot(row).signed
  if(!signed) return new Response(null,{status:path==='/api/app/manifest'?204:404})
  const {version,revision,assets}=JSON.parse(signed.payload)
  if(path==='/api/app/manifest') return Response.json({status:'ok',app:'VintageLite',version,revision,assets,...signed})
  const match=/^\/api\/app\/file\/([a-f0-9]{64})$/.exec(path)
  const f=match && assets.find(a=>a.sha===match[1])
  requireValue(f,'Файл не опубликован',404)
  const obj=await env.FILES.get(f.sha)
  requireValue(obj && obj.size===f.size,'R2 недоступен',503)
  return new Response(obj.body,{headers:{'Content-Type':'application/octet-stream','Content-Length':String(f.size),'Content-Disposition':'attachment'}})
}
