import { describe, expect, it } from 'vitest';
import { pbAll, pbMessage, pbNumber, pbOne, pbRead, pbString, pbText, pbWrite } from '../services/protobuf';

describe('protobuf, read by its wire format', () => {
  it('reads varint, length-delimited, and skips the fixed widths', () => {
    // 1: varint 150 · 2: "hi" · 3: fixed64 (skipped) · 4: varint 1
    const bytes = new Uint8Array([
      0x08, 0x96, 0x01,
      0x12, 0x02, 0x68, 0x69,
      0x19, 1, 2, 3, 4, 5, 6, 7, 8,
      0x20, 0x01,
    ]);
    const fields = pbRead(bytes);
    expect(pbNumber(fields, 1)).toBe(150);
    expect(pbString(fields, 2)).toBe('hi');
    expect(pbNumber(fields, 4)).toBe(1);
    // The fixed64 field is skipped whole, not read as a value.
    expect(pbOne(fields, 3)).toBeUndefined();
  });

  it('keeps a repeated field in order and reads a nested message', () => {
    const nested = pbWrite([{ n: 1, text: 'inner' }]);
    const bytes = new Uint8Array([
      0x08, 0x01,
      0x12, nested.length, ...nested,
      0x08, 0x02,
    ]);
    const fields = pbRead(bytes);
    expect(pbAll(fields, 1).map((field) => field.v)).toEqual([1, 2]);
    expect(pbString(pbMessage(pbOne(fields, 2)), 1)).toBe('inner');
  });

  it('stops on a truncated length rather than reading past the end', () => {
    // Field 1 says 9 bytes, and only 2 follow.
    const fields = pbRead(new Uint8Array([0x0a, 0x09, 0x61, 0x62]));
    expect(fields).toEqual([]);
  });

  it('round-trips what it writes, including a multi-byte length', () => {
    const long = 'x'.repeat(200);
    const bytes = pbWrite([{ n: 1, v: 300 }, { n: 2, text: long }]);
    const fields = pbRead(bytes);
    expect(pbNumber(fields, 1)).toBe(300);
    expect(pbString(fields, 2)).toHaveLength(200);
  });

  it('reads a missing field as empty, never as undefined text', () => {
    const fields = pbRead(new Uint8Array([0x08, 0x01]));
    expect(pbText(pbOne(fields, 9))).toBe('');
    expect(pbString(fields, 9)).toBe('');
    expect(pbMessage(pbOne(fields, 9))).toEqual([]);
    expect(pbNumber(fields, 9)).toBe(0);
  });
});
