import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html=fs.readFileSync('simple-balance-family-test.html','utf8');
const start=html.indexOf('function adminCycleKeyForDate(');
const end=html.indexOf('\nasync function adminSubmitTransactionChange',start);
assert.ok(start>=0 && end>start,'adminCycleKeyForDate helper must exist');
const source=html.slice(start,end)+'\nglobalThis.cycleKeyForTest=adminCycleKeyForDate;';
const sandbox={Date,Number,Error};
vm.runInNewContext(source,sandbox);
const cycle=sandbox.cycleKeyForTest;

test('uses member payday: before payday belongs to previous cycle',()=>{
  assert.equal(cycle('2026-12-14','15'),'2026-11-15');
});
test('uses member payday: payday begins the new cycle',()=>{
  assert.equal(cycle('2026-12-15','15'),'2026-12-15');
});
test('clamps day 31 to the last day of a short month',()=>{
  assert.equal(cycle('2026-02-28',31),'2026-02-28');
});
test('supports month-end payday in a leap year',()=>{
  assert.equal(cycle('2024-02-29',99),'2024-02-29');
});
test('refuses to guess when the member payday is unset',()=>{
  assert.throws(()=>cycle('2026-12-11',null),/起点日が未設定/);
});
test('rejects impossible calendar dates',()=>{
  assert.throws(()=>cycle('2026-02-30',25),/存在する日付/);
});
