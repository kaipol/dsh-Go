import assert from 'node:assert/strict';
import {test} from 'node:test';
import {requestAdmission} from '../bridge/dsh-go-bridge/lib/request-admission.js';

test('reuses the WebServer-authenticated Peer for the same request', () => {
  const request = {socket: {destroyed: false}};
  const peer = {principal: {kind: 'owner'}, signal: {aborted: false}};
  let lookups = 0;
  const ctx = {get() { lookups++; throw new Error('must not inspect another auth scope'); }};

  assert.deepEqual(requestAdmission(ctx, request, peer), {peer});
  assert.deepEqual(requestAdmission(ctx, request), {peer});
  assert.equal(lookups, 0);
});

test('rejects a revoked or disconnected authenticated Peer', () => {
  const revoked = {signal: {aborted: true}};
  assert.deepEqual(requestAdmission({}, {}, revoked), {rejection: 401});

  const disconnected = {signal: {aborted: false}};
  assert.deepEqual(requestAdmission({}, {socket: {destroyed: true}}, disconnected), {rejection: 401});
});

test('delegates to the legacy Connection admission fallback', () => {
  const request = {};
  const admission = {peer: {principal: {kind: 'owner'}}};
  let received;
  const ctx = {get(name) {
    assert.equal(name, 'connection');
    return {admit(value) { received = value; return admission; }};
  }};

  assert.equal(requestAdmission(ctx, request), admission);
  assert.equal(received, request);
});

test('has no admission when neither WebServer nor legacy Connection admitted the request', () => {
  assert.equal(requestAdmission({get() {}}, {}), undefined);
  assert.equal(requestAdmission(undefined, {}), undefined);
});
