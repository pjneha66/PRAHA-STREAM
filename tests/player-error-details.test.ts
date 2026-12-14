import { describe, it, expect } from 'vitest';
import {
  httpStatusExplanation,
  isReopenableFailure,
  playbackErrorMessage,
} from '../components/player/recovery';

describe('HTTP status explanations', () => {
  it('explains the actionable statuses in plain language', () => {
    expect(httpStatusExplanation(401)).toBe('The link expired. Pick another source.');
    expect(httpStatusExplanation(410)).toBe('The link expired. Pick another source.');
    expect(httpStatusExplanation(404)).toBe('The source removed this file. Pick another source.');
    expect(httpStatusExplanation(429)).toMatch(/rate-limiting/);
    expect(httpStatusExplanation(503)).toMatch(/temporarily unavailable/);
    expect(httpStatusExplanation(403)).toMatch(/refused the request/);
  });

  it('returns nothing for success codes or missing status', () => {
    expect(httpStatusExplanation()).toBe('');
    expect(httpStatusExplanation(200)).toBe('');
    expect(httpStatusExplanation(302)).toBe('');
  });
});

describe('reopen classification', () => {
  it('reopens after the connection dropped mid-stream', () => {
    expect(isReopenableFailure('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED')).toBe(true);
    expect(isReopenableFailure('ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT')).toBe(true);
    expect(isReopenableFailure('ERROR_CODE_IO_UNSPECIFIED')).toBe(true);
    expect(isReopenableFailure('ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE')).toBe(true);
  });

  it('does not reopen parse, manifest or decoder failures', () => {
    expect(isReopenableFailure('ERROR_CODE_PARSING_CONTAINER_MALFORMED')).toBe(false);
    expect(isReopenableFailure('ERROR_CODE_DECODER_INIT_FAILED')).toBe(false);
    expect(isReopenableFailure()).toBe(false);
  });
});

describe('native playback error messages', () => {
  it('puts the HTTP status, code and reason in one sentence', () => {
    expect(playbackErrorMessage({
      httpStatus: 403,
      code: 'ERROR_CODE_IO_BAD_HTTP_STATUS',
    })).toBe('HTTP 403 [ERROR_CODE_IO_BAD_HTTP_STATUS]. The source refused the request. Pick another source or open it in an external player.');
  });

  it('keeps the status readable when the code is missing', () => {
    expect(playbackErrorMessage({ httpStatus: 404 })).toBe('HTTP 404. The source removed this file. Pick another source.');
  });

  it('explains unplayable manifests and refused decoders', () => {
    expect(playbackErrorMessage({ code: 'ERROR_CODE_PARSING_MANIFEST_MALFORMED' }))
      .toContain('not playable video');
    expect(playbackErrorMessage({ code: 'ERROR_CODE_DECODER_INIT_FAILED' }))
      .toContain('could not start decoding');
  });

  it('falls back to the engine message and appends a format hint', () => {
    expect(playbackErrorMessage({ message: 'Renderer failed.' })).toBe('Renderer failed.');
    expect(playbackErrorMessage({ message: 'Renderer failed.', url: 'https://example.com/film.mkv' }))
      .toMatch(/Renderer failed\..*HEVC/);
  });
});
