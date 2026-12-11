import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html=fs.readFileSync('simple-balance-family-test.html','utf8');
const start=html.indexOf('function adminLedgerCycleNet(');
const end=html.indexOf('\nasync function adminSubmitTransactionChange',start);
assert.ok(start>=0 && end>start,'adminCycleKeyForDate helper must exist');
const source=html.slice(start,end)+'\nglobalThis.cycleKeyForTest=adminCycleKeyForDate; globalThis.ledgerNetForTest=adminLedgerCycleNet; globalThis.ledgerClosingForTest=adminLedgerClosingBalance; globalThis.eventLabelForTest=adminEventLabel;';
const sandbox={Date,Number,Error};
vm.runInNewContext(source,sandbox);
const cycle=sandbox.cycleKeyForTest;\nconst ledgerNet=sandbox.ledgerNetForTest;\nconst ledgerClosing=sandbox.ledgerClosingForTest;\nconst eventLabel=sandbox.eventLabelForTest;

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

test('calculates latest cycle using salary, income, expense, loan and repayment signs',()=>{
  const ledger={cycles:{'2026-12-01':{income:100}},events:[
    {cycle:'2026-12-01',type:'salary',amount:40},
    {cycle:'2026-12-01',type:'income',amount:10},
    {cycle:'2026-12-01',type:'expense',amount:20},
    {cycle:'2026-12-01',type:'loan',amount:50},
    {cycle:'2026-12-01',type:'repayment',amount:10}
  ]};
  assert.equal(ledgerNet(ledger,'2026-12-01'),170);
  assert.equal(ledgerClosing(ledger,'2026-12-01'),170);
});
test('carries the saved balance baseline and prior cycle net forward',()=>{
  const ledger={balanceBaselines:[{cycleKey:'2026-12-01',amount:500}],cycles:{
    '2026-12-01':{income:100},'2027-01-01':{income:50}
  },events:[
    {cycle:'2026-12-01',type:'expense',amount:20},
    {cycle:'2027-01-01',type:'repayment',amount:10}
  ]};
  assert.equal(ledgerClosing(ledger,'2027-01-01'),620);
});
test('labels each of the five supported transaction types',()=>{
  assert.deepEqual(['salary','income','expense','loan','repayment'].map(eventLabel),
    ['給与','臨時収入','支出','借入','借入返済']);
});
