import test from 'node:test';
import assert from 'node:assert/strict';
import { logAuthEvent } from '../../backend/src/services/security-audit.service.js';
test('ASVS 16.3.1: evento de login correcto y fallido sin secretos', () => {
 const items=[];
 const old=console.info;
 console.info = msg => items.push(JSON.parse(msg));
 try { logAuthEvent('success', 12); logAuthEvent('failure'); }
 finally { console.info=old; }
 assert.equal(items.length,2);
 assert.deepEqual(items.map(x=>x.outcome), ['success','failure']);
 for(const item of items) {
   assert.equal(item.event,'auth.login');
   assert.ok(Number.isFinite(Date.parse(item.at)));
   for(const key of ['password','token','email','databaseUrl','secret','ip'])
     assert.equal(Object.hasOwn(item,key),false);
 }
 assert.equal(items[0].actorId,12);
 assert.equal(items[1].actorId,undefined);
});
