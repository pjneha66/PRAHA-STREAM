/**
 * Protobuf, read by its wire format alone.
 *
 * MANGA Plus answers in protobuf and publishes no schema, so a reader cannot be
 * generated from one: the fields are walked by their wire type and numbered as
 * they come. Ported from VyseTV's `pbRead` in `mangaplus.dart`, which is the
 * same walk — no schema, no `.proto`, just the format's own three useful wire
 * types (varint, length-delimited, and the two fixed ones it skips).
 */

/** One field: its number, its varint value, and its bytes when it has any. */
export interface PbField {
  /** The field number from the key. */
  n: number;
  /** The value of a varint field (0 otherwise). */
  v: number;
  /** The bytes of a length-delimited field. */
  b?: Uint8Array;
}

/** The fields of one message, in the order they were written. */
export function pbRead(bytes: Uint8Array): PbField[] {
  const out: PbField[] = [];
  let index = 0;

  const varint = (): number => {
    let value = 0;
    let shift = 0;
    while (index < bytes.length) {
      const byte = bytes[index];
      index += 1;
      value |= (byte & 0x7f) << shift;
      if (byte < 0x80) break;
      shift += 7;
    }
    return value >>> 0;
  };

  while (index < bytes.length) {
    const key = varint();
    const field = key >> 3;
    const wire = key & 7;
    if (wire === 0) {
      out.push({ n: field, v: varint() });
    } else if (wire === 1) {
      index += 8;
    } else if (wire === 2) {
      const length = varint();
      if (index + length > bytes.length) return out;
      // A copy, not a view: the source may be a detached buffer after a fetch.
      out.push({ n: field, v: 0, b: bytes.slice(index, index + length) });
      index += length;
    } else if (wire === 5) {
      index += 4;
    } else {
      // A group (3/4) or an unknown wire type: the rest cannot be trusted.
      return out;
    }
  }
  return out;
}

const decoder = new TextDecoder();

/** A field's bytes as text, which is how its strings are written. */
export const pbText = (field: PbField | undefined): string =>
  field?.b ? decoder.decode(field.b) : '';

/** A field's bytes as a message. */
export const pbMessage = (field: PbField | undefined): PbField[] =>
  field?.b ? pbRead(field.b) : [];

/** Every field with this number, in order (a repeated field). */
export const pbAll = (fields: PbField[], number: number): PbField[] =>
  fields.filter((field) => field.n === number);

/** The first field with this number. */
export const pbOne = (fields: PbField[], number: number): PbField | undefined =>
  fields.find((field) => field.n === number);

/** A string field's text, or `''` when it is absent. */
export const pbString = (fields: PbField[], number: number): string =>
  pbText(pbOne(fields, number));

/** A varint field's value, or 0 when it is absent. */
export const pbNumber = (fields: PbField[], number: number): number =>
  pbOne(fields, number)?.v ?? 0;

/**
 * A protobuf message written by hand, for the one request that needs one —
 * MANGA Plus's device registration is a GET with query parameters, so this is
 * only here for tests and for any future body. A varint key and value, then a
 * length-delimited payload.
 */
export function pbWrite(fields: Array<{ n: number; v?: number; text?: string }>): Uint8Array {
  const bytes: number[] = [];
  const varint = (value: number) => {
    let rest = value >>> 0;
    while (rest >= 0x80) {
      bytes.push((rest & 0x7f) | 0x80);
      rest >>>= 7;
    }
    bytes.push(rest);
  };
  for (const field of fields) {
    if (typeof field.text === 'string') {
      const payload = new TextEncoder().encode(field.text);
      varint((field.n << 3) | 2);
      varint(payload.length);
      bytes.push(...payload);
      continue;
    }
    varint((field.n << 3) | 0);
    varint(field.v ?? 0);
  }
  return new Uint8Array(bytes);
}
