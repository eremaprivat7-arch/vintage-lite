import {classify, snapshot, seal, serve} from './resources.mjs'
const json=(data,status=200,headers={})=>Response.json(data,{status,headers})
function check(ok,message,status=400){if(!ok)throw json({error:message},status)}
const digest=async data=>new Uint8Array(await crypto.subtle.digest('SHA-256',typeof data==='string'?new TextEncoder().encode(data):data))
const hex=bytes=>Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('')
const max=32*1024*1024
async function handle(r,e){
 const u=new URL(r.url), path=u.pathname, post=r.method==='POST'
 const local=u.hostname==='127.0.0.1'||u.hostname==='localhost'
 check(local||u.protocol==='https:','Требуется HTTPS',403)
 if(!path.startsWith('/api/'))return e.ASSETS.fetch(r)
 check(post||r.method==='GET','Метод недоступен',405)
 if(post)check(r.headers.get('Origin')===u.origin&&r.headers.get('X-Panel')==='1','Недопустимый источник',403)
 const q=(sql,...p)=>p.length?e.DB.prepare(sql).bind(...p):e.DB.prepare(sql)
 if(!post && path.startsWith('/api/app/'))return serve(path,q,e)
 const now=Date.now(), cookie=local?'vl':'__Host-vl'
 const sid=hex(await digest((r.headers.get('Cookie')||'').split('; ').find(v=>v.startsWith(cookie+'='))?.slice(cookie.length+1)||''))
 const set=(id,age)=>({'Set-Cookie':cookie+'='+id+'; Path=/; HttpOnly; SameSite=Strict; Max-Age='+age+(local?'':'; Secure')})
 const body=async()=>{try{return await r.json()}catch{check(false,'Неверный JSON')}}
 if(path==='/api/login'&&post){
  check(e.ADMIN_PASSWORD?.length>=16,'Задайте ADMIN_PASSWORD от 16 символов',503)
  const ip=r.headers.get('CF-Connecting-IP')||'local'
  await q('DELETE FROM attempts WHERE until_ts<=?',now).run()
  const count=await q('INSERT INTO attempts VALUES(?,?,1) ON CONFLICT(ip) DO UPDATE SET n=n+1 RETURNING n',ip,now+600000).first()
  check(count.n<=8,'Попробуйте через 10 минут',429)
  const a=await digest(String((await body())?.password||'')),b=await digest(e.ADMIN_PASSWORD)
  let diff=0
  for(let i=0;i<32;i++)diff|=a[i]^b[i]
  check(!diff,'Неверный пароль',401)
  const token=hex(crypto.getRandomValues(new Uint8Array(32)))
  await q('DELETE FROM attempts WHERE ip=?',ip).run()
  await q('DELETE FROM sessions WHERE expires<=? OR id=?',now,sid).run()
  await q('INSERT INTO sessions VALUES(?,?)',hex(await digest(token)),now+28800000).run()
  return json({},200,set(token,28800))
 }
 check(await q('SELECT 1 FROM sessions WHERE id=? AND expires>?',sid,now).first(),'Войдите в панель',401)
 if(post&&path==='/api/logout'){
  await q('DELETE FROM sessions WHERE id=?',sid).run()
  return json({},200,set('',0))
 }
 const s=await q('SELECT * FROM panel').first()
 const release=async id=>{
  const row=await q('SELECT * FROM releases WHERE id=?',id).first()
  check(row,'Версия не найдена',404)
  return snapshot(row)
 }
 let d=JSON.parse(s.draft)
 if(!post){
  if(path==='/api/state')return json({rev:s.rev,draft:d,live:s.live?await release(s.live):null,history:(await q('SELECT id,version,notes,created,source FROM releases WHERE id<=? ORDER BY id DESC',s.live||0).all()).results})
  const v=Number(u.searchParams.get('id'))
  const snap=v?await release(v):d
  check(snap,'Нет версии',404)
  if(path==='/api/release')return json(snap)
  check(path==='/api/file','Не найдено',404)
  const f=snap.files.find(x=>x.name===u.searchParams.get('name'))
  check(f,'Файл не найден',404)
  const obj=await e.FILES.get(f.sha)
  check(obj,'Объект недоступен',503)
  const bytes=await obj.arrayBuffer()
  check(hex(await digest(bytes))===f.sha,'Ошибка SHA-256',500)
  return new Response(bytes,{headers:{'Content-Type':'application/octet-stream','Content-Disposition':"attachment; filename*=UTF-8''"+encodeURIComponent(f.name)}})
 }
 const upload=path==='/api/upload'
 const x=upload?Object.fromEntries(u.searchParams):await body()
 check(x&&Number(x.rev)===s.rev,'Данные изменились. Обновите страницу',409)
 let pub=null
 if(path==='/api/new'){
  check(!d,'Уже есть черновик')
  d={version:'',notes:'',files:s.live?(await release(s.live)).files:[]}
 }else if(path==='/api/restore'){
  check(!d,'Сначала опубликуйте или отмените черновик')
  const old=await release(Number(x.id))
  pub={version:'restore-'+(s.live+1)+'-'+crypto.randomUUID().slice(0,6),notes:'Восстановлена версия '+old.version,source:old.id,files:old.files}
 }else{
  check(d,'Создайте черновик')
  if(upload){
   const name=String(x.name||'').normalize('NFC').trim()
   check(name&&name.length<=180&&!/[\\/:*?"<>|\x00-\x1f\x7f]/.test(name)&&!name.endsWith('.'),'Недопустимое имя')
   const i=d.files.findIndex(f=>f.name===x.replace)
   check(!x.replace||i>=0,'Файл для замены не найден')
   check(!d.files.some((f,j)=>j!==i&&f.name.toLowerCase()===name.toLowerCase()),'Имя занято. Используйте «Заменить»')
   check(Number(r.headers.get('content-length')??Infinity)<=max,'Лимит 32 МБ',413)
   const data=await r.arrayBuffer(),sha=hex(await digest(data))
   check(data.byteLength<=max&&sha===x.sha,'Ошибка SHA-256')
   const kind=classify(name,data)
   await e.FILES.put(sha,data,{sha256:sha,httpMetadata:{contentType:'application/octet-stream'}})
   const file={kind,uid:d.files[i]?.uid||crypto.randomUUID(),name,size:data.byteLength,sha,date:now}
   if(i<0)d.files.push(file)
   else d.files[i]=file
  }else if(path==='/api/remove'){
   check(Array.isArray(x.names)&&x.names.length&&x.confirm===true,'Подтвердите удаление')
   d.files=d.files.filter(f=>!x.names.includes(f.name))
  }else if(path==='/api/discard'&&x.confirm===true)d=null
  else if(path==='/api/save'||path==='/api/publish'){
   check(typeof x.version==='string'&&x.version.length<=64&&typeof x.notes==='string'&&x.notes.length<=2000,'Проверьте поля')
   d.version=x.version.trim();d.notes=x.notes
   if(path==='/api/publish'){
    check(/^[\w][\w.+-]*$/.test(d.version)&&!d.version.startsWith('restore-'),'Введите номер версии, например 1.0.0')
    check(d.files.some(f=>f.kind)||s.live,'Добавьте ресурс')
    check(!await q('SELECT 1 FROM releases WHERE version=?',d.version).first(),'Версия уже существует')
    pub=d
   }
  }else check(false,'Неизвестное действие',404)
 }
 if(pub){pub.created=now;await seal(e,pub,s.rev+1)}
 check(new TextEncoder().encode(JSON.stringify(pub||d)).length<900000,'Слишком большой список файлов')
 const result=await q('UPDATE panel SET rev=rev+1,draft=?,publish=? WHERE rev=?',pub||!d?null:JSON.stringify(d),pub?JSON.stringify(pub):null,s.rev).run()
 check(result.meta.changes,'Данные изменились. Обновите страницу',409)
 return json({rev:s.rev+1})
}
export default {async fetch(r,e){
 let res
 try{res=await handle(r,e)}catch(err){res=err instanceof Response?err:json({error:'Ошибка хранилища. Проверьте D1 и R2'},500)}
 const out=new Response(res.body,res)
 for(const [k,v] of Object.entries({'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Content-Security-Policy':"default-src 'self'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; form-action 'self'",'Referrer-Policy':'no-referrer'}))out.headers.set(k,v)
 return out
}}

