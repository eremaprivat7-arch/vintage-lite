import {DatabaseSync} from 'node:sqlite'
import {createServer} from 'node:http'
import {readFileSync,mkdirSync,statSync,existsSync} from 'node:fs'
import {readFile,writeFile} from 'node:fs/promises'
import worker from './worker.mjs'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
export function adapter(dir,password){
 mkdirSync(dir+'/objects',{recursive:true})
 const db=new DatabaseSync(dir+'/db.sqlite')
 if(!db.prepare("SELECT 1 FROM sqlite_master WHERE name='panel'").get())db.exec('BEGIN;'+readFileSync('migrations/0001_files.sql','utf8')+'COMMIT;')
 return {ADMIN_PASSWORD:password,DB:{prepare(sql){
  const stmt=db.prepare(sql)
  function bound(...args){return {bind:bound,first:()=>stmt.get(...args),all:()=>({results:stmt.all(...args)}),run:()=>({meta:stmt.run(...args)})}}
  return bound()
 }},FILES:{put:(id,b)=>writeFile(dir+'/objects/'+id,new Uint8Array(b)),head:id=>existsSync(dir+'/objects/'+id)?statSync(dir+'/objects/'+id):null,get:async id=>{const bytes=await readFile(dir+'/objects/'+id);return {size:bytes.length,body:bytes,arrayBuffer:()=>bytes,json:()=>JSON.parse(bytes)}}},
 ASSETS:{async fetch(r){
  const path=new URL(r.url).pathname
  const type=new Map([['/','text/html'],['/admin.js','text/javascript'],['/style.css','text/css']]).get(path)
  return type?new Response(await readFile('public'+(path==='/'?'/index.html':path)),{headers:{'Content-Type':type+'; charset=utf-8'}}):new Response(null,{status:404})
 }},close:()=>db.close()}
}
if(process.argv[1]===fileURLToPath(import.meta.url)){
 const env=adapter('.local',readFileSync('.dev.vars','utf8').trim().split('=')[1])
 env.RESOURCE_SIGNING_PKCS8=process.env.RESOURCE_SIGNING_PKCS8
 const port=Number(process.argv[2]||8787),origin='http://127.0.0.1:'+port
 createServer(async(req,res)=>{
  try{
   if(req.headers.host!=='127.0.0.1:'+port){res.writeHead(403).end();return}
   const r=new Request(origin+req.url,{method:req.method,headers:req.headers,body:req.method==='POST'?req:undefined,duplex:'half'})
   const out=await worker.fetch(r,env)
   res.writeHead(out.status,Object.fromEntries(out.headers)).end(Buffer.from(await out.arrayBuffer()))
  }catch{res.writeHead(400).end()}
 }).listen(port,'127.0.0.1',()=>console.log(origin))
}

