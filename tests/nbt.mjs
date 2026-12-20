// Test helper: build gzip NBT shaped like a Forestry bee stack, as beedump writes it (hex).
import zlib from 'node:zlib';
// tiny NBT writer: {type, value} trees, enough for a Forestry bee stack
export const nbt = (() => {
  const parts = []; const b = n => parts.push(Buffer.from(n));
  const u8 = v => b([v & 255]), i16 = v => { const x = Buffer.alloc(2); x.writeInt16BE(v); parts.push(x); };
  const i32 = v => { const x = Buffer.alloc(4); x.writeInt32BE(v); parts.push(x); };
  const str = s => { const x = Buffer.from(s, 'utf8'); i16(x.length); parts.push(x); };
  const T = { byte: 1, short: 2, int: 3, long: 4, float: 5, double: 6, string: 8, list: 9, compound: 10, intArray: 11 };
  const val = ([t, v]) => {
    if (t === 'byte') u8(v); else if (t === 'short') i16(v); else if (t === 'int') i32(v);
    else if (t === 'long') { const x = Buffer.alloc(8); x.writeBigInt64BE(BigInt(v)); parts.push(x); }
    else if (t === 'float') { const x = Buffer.alloc(4); x.writeFloatBE(v); parts.push(x); }
    else if (t === 'double') { const x = Buffer.alloc(8); x.writeDoubleBE(v); parts.push(x); }
    else if (t === 'string') str(v);
    else if (t === 'list') { u8(T[v[0]]); i32(v[1].length); v[1].forEach(e => val([v[0], e])); }
    else if (t === 'intArray') { i32(v.length); v.forEach(i32); }
    else if (t === 'compound') { for (const [k, c] of Object.entries(v)) { u8(T[c[0]]); str(k); val(c); } u8(0); }
  };
  return root => { parts.length = 0; u8(10); str(''); val(['compound', root]); return Buffer.concat(parts); };
})();
const chrom = (slot, a, i) => ({ Slot: ['byte', slot], UID0: ['string', a], UID1: ['string', i] });
export const beeTag = (active, inactive, tTol = 'forestry.toleranceBoth5', hTol = 'forestry.toleranceNone', fert = 'forestry.fertilityNormal') => zlib.gzipSync(nbt({
  Health: ['int', 50], IsAnalyzed: ['byte', 1], Mate: ['compound', {}], Weight: ['double', 0.5], Born: ['long', 123456789012], Speed: ['float', 0.6], Ter: ['intArray', [9, 6, 9]],
  Genome: ['compound', { Chromosomes: ['list', ['compound', [chrom(1, 'forestry.speedSlow', 'forestry.speedSlow'), chrom(0, active, inactive), chrom(4, tTol, 'forestry.toleranceNone'), chrom(7, hTol, hTol), chrom(3, fert, 'forestry.fertilityLow')]]] }],
})).toString('hex');

