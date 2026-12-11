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
