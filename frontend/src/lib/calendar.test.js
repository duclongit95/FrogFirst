import { test } from 'node:test';
import assert from 'node:assert/strict';
import { blockDuration, dropBlock, layoutDay, blockGeometry, nowOffset, hmToMin, minToHm } from './calendar.js';

test('durations round up to 30-minute multiples', () => {
  assert.equal(blockDuration(null), 30);
  assert.equal(blockDuration(10), 30);
  assert.equal(blockDuration(30), 30);
  assert.equal(blockDuration(31), 60);
  assert.equal(blockDuration(50), 60);
  assert.equal(blockDuration(150), 150);
});

test('dropBlock snaps to the slot and clamps to 22:00', () => {
  assert.deepEqual(dropBlock(hmToMin('09:00'), 60), { start: '09:00', end: '10:00' });
  assert.deepEqual(dropBlock(hmToMin('09:17'), 30), { start: '09:00', end: '09:30' });
  assert.deepEqual(dropBlock(hmToMin('21:00'), 120), { start: '21:00', end: '22:00' });
  assert.deepEqual(dropBlock(hmToMin('21:45'), 30), { start: '21:30', end: '22:00' });
  assert.deepEqual(dropBlock(hmToMin('05:00'), 30), { start: '06:00', end: '06:30' });
});

test('layoutDay puts overlapping blocks side by side, reuses free lanes', () => {
  const out = layoutDay([
    { id: 'a', start: '09:00', end: '10:00' },
    { id: 'b', start: '09:30', end: '11:00' },
    { id: 'c', start: '10:00', end: '10:30' },
    { id: 'd', start: '13:00', end: '13:30' },
  ]);
  const by = Object.fromEntries(out.map((o) => [o.id, o]));
  assert.equal(by.a.lane, 0);
  assert.equal(by.b.lane, 1);
  assert.equal(by.c.lane, 0, 'a has ended at 10:00 so lane 0 is free');
  assert.equal(by.a.lanes, 2);
  assert.equal(by.c.lanes, 2);
  assert.equal(by.d.lane, 0);
  assert.equal(by.d.lanes, 1, 'separate cluster');
});

test('layoutDay handles three-way overlap and bad blocks', () => {
  const out = layoutDay([
    { id: 'a', start: '08:00', end: '09:00' }, { id: 'b', start: '08:00', end: '08:30' }, { id: 'c', start: '08:15', end: '08:45' },
    { id: 'bad', start: 'x', end: '09:00' }, { id: 'rev', start: '12:00', end: '11:00' },
  ]);
  assert.equal(out.length, 4);
  assert.deepEqual(out.filter((o) => o.startMin < 600).map((o) => o.lanes), [3, 3, 3]);
  const rev = out.find((o) => o.id === 'rev');
  assert.equal(rev.endMin - rev.startMin, 30, 'reversed block gets one slot');
});

test('geometry clips to the grid; now line', () => {
  assert.deepEqual(blockGeometry({ startMin: hmToMin('06:00'), endMin: hmToMin('07:30') }), { top: 0, height: 3, clippedTop: false, clippedBottom: false });
  assert.deepEqual(blockGeometry({ startMin: hmToMin('05:00'), endMin: hmToMin('06:30') }), { top: 0, height: 1, clippedTop: true, clippedBottom: false });
  assert.equal(blockGeometry({ startMin: hmToMin('22:30'), endMin: hmToMin('23:00') }), null);
  assert.equal(nowOffset(new Date(2026, 11, 5, 7, 15)), 2.5);
  assert.equal(nowOffset(new Date(2026, 11, 5, 23, 0)), null);
  assert.equal(minToHm(hmToMin('13:05')), '13:05');
});
