import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {DatabaseSync} from "node:sqlite";
import worker from "../license-server/src/index.js";

const db = new DatabaseSync(":memory:");
function migrate(name) {
  db.exec(readFileSync(new URL("../license-server/migrations/" + name, import.meta.url), "utf8"));
}
for (const name of ["0001_init.sql", "0002_patch_mode.sql", "0006_app_releases.sql"]) migrate(name);
const now = Math.floor(Date.now() / 1000);
const target = "VL-TARGET-123456789", donor = "VL-DONOR-123456789";
const device = "11111111-1111-4111-8111-111111111111";
const other = "22222222-2222-4222-8222-222222222222";
function issue(key, lifetime, expires = null) {
  const digest = createHash("sha256").update(key).digest("hex");
  return db.prepare("INSERT INTO licenses(digest,label,seats,lifetime,expires,created) VALUES(?,?,2,?,?,?)")
    .run(digest, key.slice(-4), lifetime, expires, now).lastInsertRowid;
}
const targetID = issue(target, 86400, now + 21600);
issue(donor, 259200);
db.prepare("INSERT INTO devices VALUES(?,?,0)").run(targetID, device);
const snapshot = () => JSON.stringify(["licenses", "devices"].map(t => db.prepare("SELECT * FROM " + t).all()));
const original = snapshot();
migrate("0012_license_renewals.sql");
assert.equal(snapshot(), original);
function prepare(sql, values = []) {
  return {
    bind: (...args) => prepare(sql, args),
    first: async () => db.prepare(sql).get(...values),
    run: async () => ({meta: db.prepare(sql).run(...values)})
  };
}
async function call(path, fields) {
  const request = new Request("https://example.test/api/" + path, {
    method: "POST", body: JSON.stringify({key: target, device, app_version: "2.3.4", app_build: "34", ...fields})
  });
  return worker.fetch(request, {DB: {prepare}});
}
const renew = (key, fields = {}) => call("renew", {renewal_key: key, ...fields});
assert.equal((await renew(donor, {device: other})).status, 409);
assert.equal((await renew(target)).status, 409);
const alreadyUsed = "VL-ALREADY-USED-1234";
issue(alreadyUsed, 86400);
assert.equal((await call("check", {key: alreadyUsed, device: other})).status, 200);
assert.equal((await renew(alreadyUsed)).status, 409);
const responses = await Promise.all([renew(donor), renew(donor)]);
assert.deepEqual(responses.map(r => r.status), [200, 200]);
assert.equal(db.prepare("SELECT expires FROM licenses WHERE id=?").get(targetID).expires, now + 21600 + 259200);
for (const id of [device, other]) assert.equal((await call("check", {key: donor, device: id})).status, 403);
assert.equal((await call("check", {app_version: "2.3.3", app_build: "33"})).status, 200);
assert.equal(db.prepare("SELECT count(*) AS n FROM license_renewals").get().n, 1);
const second = "VL-SECOND-TARGET-9876";
const secondID = issue(second, 86400, now + 86400);
db.prepare("INSERT INTO devices VALUES(?,?,0)").run(secondID, other);
assert.equal((await renew(donor, {key: second, device: other})).status, 409);
console.log("PASS migration preserves keys, renewal adds 3 days to 6 hours, retries credit once, consumed or activated donors cannot be reused");

/* Integration test with an in-memory database and an ephemeral Ed25519 pair. */
import {generateKeyPairSync,verify} from 'node:crypto';
const {publicKey,privateKey}=generateKeyPairSync('ed25519');
migrate('0013_release_seal.sql');
const text_sha='a'.repeat(64);
db.prepare("INSERT OR REPLACE INTO app_releases(version,build,text_sha) VALUES('2.3.9','37',?)").run(text_sha);
const testKey='VL-SEALED-TEST-238';
issue(testKey,86400);
const oldFields={key:testKey,device,app_version:'2.3.7',app_build:'35'};
const beforeBlock=await call('check',oldFields);
assert.equal(beforeBlock.status,200);
assert.equal((await beforeBlock.json()).token,undefined);
db.exec("UPDATE app_releases SET blocked=1 WHERE version='2.3.7' AND build='35'");
assert.equal((await call('check',oldFields)).status,503);
console.log('PASS: 2.3.7 compatibility and isolated admin block (in-memory test)');
const check238=async()=>worker.fetch(new Request('https://example.test/api/check',{
 method:'POST',body:JSON.stringify({key:testKey,device,app_version:'2.3.9',app_build:'37',text_sha})
}),{DB:{prepare},TOKEN_ED25519_PRIVATE_KEY:privateKey.export({type:'pkcs8',format:'der'}).toString('base64')});
const response238=await check238();
assert.equal(response238.status,200);
const pieces=(await response238.json()).token.split('.');
const signature=Buffer.from(pieces.pop(),'base64url');
assert(verify(null,Buffer.from(pieces.join('.')),publicKey,signature));
const claims=JSON.parse(Buffer.from(pieces[2],'base64url'));
assert.equal(claims.t,text_sha);
assert.equal(claims.i,'vintagelite');
assert.equal(claims.d,createHash('sha256').update(device.toLowerCase()).digest('hex').slice(0,16));
assert.equal(claims.k,createHash('sha256').update(testKey).digest('hex').slice(0,16));
console.log('PASS: 2.3.9 signed response');

