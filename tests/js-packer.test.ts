import { describe, expect, it } from 'vitest';
import { unpackJs } from '../services/jsPacker';

/** The packer's own encoding, written out so a round trip can be checked. */
function pack(source: string, words: string[], radix = 62): string {
  const key = (index: number): string => {
    const digit = index % radix;
    const rest = index < radix ? '' : key(Math.floor(index / radix));
    return rest + (digit > 35 ? String.fromCharCode(digit + 29) : digit.toString(36));
  };
  let payload = source;
  words.forEach((word, index) => {
    if (!word) return;
    payload = payload.split(word).join(key(index));
  });
  return `eval(function(p,a,c,k,e,d){e=function(c){return c.toString(36)};return p}('${payload}',${radix},${words.length},'${words.join('|')}'.split('|').join('|')}'.split('|'),0,{}))`;
}

describe('the JS packer, decoded', () => {
  it('leaves a body that is not packed alone', () => {
    expect(unpackJs('var pix = "https://x/";')).toBeNull();
    expect(unpackJs('')).toBeNull();
  });

  it('unpacks a body whose dictionary is empty', () => {
    expect(unpackJs("}('a=1',62,0,''.split('|'))")).toBe('a=1');
  });

  it('substitutes the dictionary, and only on whole words', () => {
    // Key "0" is the first word: the packer writes 0 where the word stood.
    const packed = "}('0(\"hi\")',62,1,'alert'.split('|'))";
    expect(unpackJs(packed)).toBe('alert("hi")');
    // A key inside a longer identifier is not a key of its own.
    expect(unpackJs("}('x0y 0',62,1,'alert'.split('|'))")).toBe('x0y alert');
  });

  it('reads the pictures a FoxHere reader packs', () => {
    const source = 'var pix = "https://img.example/c/";var pvalue = ["001.jpg"];pvalue[i] = pix + pvalue[i];';
    const packed = pack(source, ['pix', 'pvalue', 'img']);
    const unpacked = unpackJs(packed);
    expect(unpacked).toContain('var pix = "https://img.example/c/";');
    expect(unpacked).toContain('["001.jpg"]');
  });

  it('unpacks escaped quotes and keeps a missing word as its own key', () => {
    // The second word is empty, so its key must survive as itself.
    const packed = "}('0 \\'1\\' 1',62,2,'alert|'.split('|'))";
    expect(unpackJs(packed)).toBe("alert '1' 1");
  });
});
