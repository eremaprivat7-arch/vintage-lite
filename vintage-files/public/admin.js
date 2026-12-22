'use strict'
const $=id=>document.getElementById(id)
const el=(parent,tag,text='')=>{const n=document.createElement(tag);n.textContent=text;parent.append(n);return n}
const date=t=>new Date(t).toLocaleString('ru-RU')
const size=n=>n<1024?n+' Б':n<1048576?(n/1024).toFixed(1)+' КБ':(n/1048576).toFixed(2)+' МБ'
let state={},mode='',snap,selected=new Set(),timer,dirty=false,queue=Promise.resolve(),messageTimer
function toast(s){clearTimeout(messageTimer);$('toast').hidden=false;$('toast').textContent=s;messageTimer=setTimeout(()=>$('toast').hidden=true,5500)}
async function api(path,x,file){
 const res=await fetch('/api/'+path,x?{method:'POST',headers:{'X-Panel':'1','Content-Type':file?'application/octet-stream':'application/json'},body:file||JSON.stringify({...x,rev:state.rev})}:{})
 if(res.status===401){$('login').hidden=false;$('app').hidden=$('logout').hidden=true}
 const out=await res.json()
 if(!res.ok)throw Error(out.error)
 if(out.rev!==undefined)state.rev=out.rev
 return out
}
function run(fn){queue=queue.then(fn).catch(e=>toast(e.message));return queue}
const fields=()=>({version:$('version').value,notes:$('notes').value})
async function save(){
 clearTimeout(timer)
 while(dirty){
  const values=fields()
  await api('save',values)
  Object.assign(state.draft,values)
  dirty=JSON.stringify(values)!==JSON.stringify(fields())
 }
 $('saved').textContent='✓ Черновик сохранён'
}
$('version').oninput=$('notes').oninput=()=>{
 dirty=true;$('saved').textContent='Сохраняю…';clearTimeout(timer);timer=setTimeout(()=>run(save),400)
}
window.onbeforeunload=e=>{if(dirty)e.preventDefault()}
function act(fn){return run(async()=>{ $('app').inert=true;try{await save();await fn()}finally{$('app').inert=false} })}
function button(parent,text,fn,cls=''){
 const b=el(parent,'button',text);b.className=cls;b.onclick=()=>act(fn)
}
async function load(next){
 state=await api('state')
 $('login').hidden=true;$('app').hidden=$('logout').hidden=false
 await view(next||(state.draft?'draft':'current'))
}
async function change(path,x,next){await api(path,x);await load(next)}
function restore(v){
 if(state.draft)throw Error('Сначала опубликуйте или отмените черновик')
 if(confirm('Восстановить '+v.version+' как новую публикацию? Старые архивные версии без подписи вернут встроенные ресурсы.'))return change('restore',{id:v.id},'current')
}
function diff(a,b){
 const map=files=>new Map(files.map(f=>[f.uid||f.name,f]))
 const before=map(a),after=map(b),added=[],removed=[],replaced=[]
 for(const [key,f] of after){
  const old=before.get(key)
  if(!old)added.push(f.name)
  else if(old.sha!==f.sha||old.name!==f.name)replaced.push(old.name===f.name?f.name:old.name+' → '+f.name)
 }
 for(const [key,f] of before)if(!after.has(key))removed.push(f.name)
 return [['Добавлены',added],['Удалены',removed],['Заменены',replaced]].filter(x=>x[1].length).map(([k,v])=>k+' · '+v.join(', ')).join('\n')||'Состав файлов не изменился'
}
async function view(next,id){
 const edit=next==='draft',hist=next==='history',detail=next==='detail'
 const get=id=>api('release?id='+id)
 const data=detail?await get(id):edit?state.draft:state.live
 const prev=detail&&id>1?await get(id-1):edit?state.live:null
 mode=next;snap=data;selected.clear();$('search').value=''
 for(const n of ['current','draft','history'])$(n).classList.toggle('active',n===(detail?'history':mode))
 $('draft').hidden=!state.draft
 $('archive').hidden=hist
 $('editor').hidden=$('buttons').hidden=$('drop').hidden=!edit
 $('status').textContent=hist?'ПУБЛИКАЦИИ':edit?'ЧЕРНОВИК':detail?'АРХИВ':data?'ТЕКУЩАЯ ВЕРСИЯ':'НАЧАЛО РАБОТЫ'
 $('title').textContent=hist?'История версий':edit?'Новая версия':data?'Версия '+data.version:'Файлы VintageLite'
 $('description').textContent=hist?(state.history.length?'':'Публикаций пока нет'):edit?'':data?date(data.created)+'  ·  '+data.notes:'Создайте первую версию и добавьте файлы.'
 $('changes').textContent=detail||edit?diff(prev?.files||[],data.files):''
 const actions=$('actions'),list=$('timeline')
 actions.replaceChildren();list.replaceChildren()
 if(hist){
  for(const v of state.history){
   const card=el(list,'article'),line=el(card,'div');line.className='row'
   el(line,'strong',v.version);el(line,'span',date(v.created))
   button(line,'Состав и изменения',()=>view('detail',v.id))
   if(v.id!==state.live.id)button(line,'Восстановить',()=>restore(v))
   el(card,'p',v.notes)
  }
  return
 }
 if(edit){
  $('version').value=data.version;$('notes').value=data.notes
  $('saved').textContent='✓ Черновик сохранён'
  button(actions,'Отменить черновик',()=>confirm('Отменить все изменения черновика?')&&change('discard',{confirm:true},'current'),'danger')
  button(actions,'Опубликовать обновление',()=>confirm('Опубликовать '+fields().version+'? '+(data.files.some(f=>f.kind)?'Ресурсы станут общедоступны.':'Все замены будут сняты.'))&&change('publish',fields(),'current'),'primary')
 }else if(detail){
  button(actions,'← К истории',()=>view('history'))
  if(id!==state.live.id)button(actions,'Восстановить',()=>restore(data),'primary')
 }else button(actions,state.draft?'Открыть черновик':'＋ Создать версию',()=>state.draft?view('draft'):change('new',{},'draft'),'primary')
 table()
}
function table(){
 const files=snap?.files||[],shown=files.filter(f=>f.name.toLowerCase().includes($('search').value.toLowerCase()))
 $('scope').textContent=(mode==='draft'?'После публикации будут общедоступны только проверенные ресурсы':'Опубликованные ресурсы')+' · '+files.filter(f=>f.kind).length+' из 40. Архивные файлы остаются приватными.'
 $('rows').replaceChildren()
 $('total').textContent=files.length+' файл(ов)  ·  '+size(files.reduce((s,f)=>s+f.size,0))+(selected.size?'  ·  Выбрано '+selected.size:'')
 $('remove').disabled=!selected.size;$('replace').disabled=selected.size!==1
 $('all').hidden=mode!=='draft';$('all').checked=!!shown.length&&shown.every(f=>selected.has(f.name))
 $('all').onchange=()=>{for(const f of shown)selected[$('all').checked?'add':'delete'](f.name);table()}
 $('empty').textContent=shown.length?'':files.length?'Ничего не найдено':'Здесь появятся файлы версии'
 $('empty').hidden=!!shown.length
 for(const f of shown){
  const row=el($('rows'),'tr'),cell=el(row,'td')
  if(mode==='draft'){
   const c=el(cell,'input');c.type='checkbox';c.checked=selected.has(f.name);c.setAttribute('aria-label',f.name)
   c.onchange=()=>{selected[c.checked?'add':'delete'](f.name);table()}
  }
  el(row,'td',f.name).title='SHA-256 '+f.sha
  el(row,'td',({json:'JSON',image:'Изображение',sound:'Звук',locale:'Перевод'})[f.kind]||'Архив · приватный')
  el(row,'td',size(f.size));el(row,'td',date(f.date))
  const link=el(el(row,'td'),'a','Скачать ↓');link.href='/api/file?'+new URLSearchParams({id:snap.id||0,name:f.name});link.download=f.name
 }
}
$('search').oninput=table
for(const n of ['current','draft','history'])$(n).onclick=()=>act(()=>view(n))
$('remove').onclick=()=>act(()=>confirm('Удалить из черновика?\n'+[...selected].join('\n'))&&change('remove',{names:[...selected],confirm:true},'draft'))
function choose(multi){$('picker').value='';$('picker').multiple=multi;$('picker').click()}
$('add').onclick=$('drop').onclick=()=>choose(true)
$('replace').onclick=()=>choose(false)
$('picker').onchange=e=>upload([...e.target.files],e.target.multiple?'':[...selected][0])
$('drop').ondragover=e=>{e.preventDefault();$('drop').className='over'}
$('drop').ondragleave=()=>$('drop').className=''
$('drop').ondrop=e=>{e.preventDefault();$('drop').className='';upload([...e.dataTransfer.files],'')}
function upload(files,replace){
 if(!files.length)return
 if(replace&&!confirm('Заменить '+replace+' на '+files[0]?.name+'?'))return
 act(async()=>{
  let n=0
  try{
   for(const f of files){
    toast('Загрузка '+(++n)+' / '+files.length+' · '+f.name)
    if(f.size>33554432)throw Error(f.name+' превышает 32 МБ')
    const sha=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',await f.arrayBuffer())),v=>v.toString(16).padStart(2,'0')).join('')
    await api('upload?'+new URLSearchParams({rev:state.rev,name:f.name,replace,sha}),{},f)
   }
   toast('Загружено файлов — '+n)
  }finally{await load('draft')}
 })
}
$('login').onsubmit=e=>{e.preventDefault();run(async()=>{await api('login',{password:$('password').value});$('password').value='';await load()})}
$('logout').onclick=()=>run(async()=>{await save();await api('logout',{});dirty=false;location.reload()})
run(()=>load().catch(e=>{if(e.message!=='Войдите в панель')throw e}))


for(const [name,bytes] of Object.entries({"VintageAnime.png":2510544,"VintageLogo.jpg":54617,"button-tap.m4a":6829,"patch-off.m4a":18344,"patch-on.m4a":20208,"en.lproj/Localizable.strings":81616,"vi.lproj/Localizable.strings":93356,"zh-Hans.lproj/Localizable.strings":79638}))el($('builtins'),'p',name+' · '+size(bytes))
