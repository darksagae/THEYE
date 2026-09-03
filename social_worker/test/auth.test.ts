import { describe, expect, it } from 'vitest';
import { authorised, timingSafeEqual } from '../src/auth.js';

const request = (header?: string) =>
  new Request('https://worker.invalid/v1/health', {
    headers: header === undefined ? {} : { authorization: header },
  });

describe('who may talk to the worker', () => {
  it('accepts the install token', () => {
    expect(authorised(request('Bearer secret-token'), 'secret-token')).toBe(true);
  });

  it('rejects a wrong token, a missing header and the wrong scheme', () => {
    expect(authorised(request('Bearer nope'), 'secret-token')).toBe(false);
    expect(authorised(request(), 'secret-token')).toBe(false);
    expect(authorised(request('Basic secret-token'), 'secret-token')).toBe(false);
  });

  it('rejects a token that is merely a prefix of the real one', () => {
    expect(authorised(request('Bearer secret'), 'secret-token')).toBe(false);
  });

  it('compares without short-circuiting on the first wrong character', () => {
    // A plain === returns as soon as two bytes differ, which on a public HTTPS
    // endpoint lets an attacker recover the token a character at a time.
    expect(timingSafeEqual('abcdef', 'abcdef')).toBe(true);
    expect(timingSafeEqual('abcdef', 'zbcdef')).toBe(false);
    expect(timingSafeEqual('abcdef', 'abcdez')).toBe(false);
    expect(timingSafeEqual('abc', 'abcdef')).toBe(false);
  });
});
