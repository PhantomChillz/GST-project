const alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
const shapes = [
  'DDLLLLLDDDDLAAA', // PAN-based
  'DDLLLLDDDDDLAAA', // TAN-based
  'DDDDLLLDDDDD NRA'.replace(' ', ''), // non-resident temporary registration
];
const patterns = shapes.map(shape => new RegExp('^' + [...shape].map(character => ({
  D: '[0-9]', L: '[A-Z]', A: '[0-9A-Z]',
})[character] ?? character).join('') + '$'));

export function normalizeGstin(value) {
  return typeof value === 'string' ? value.toUpperCase().replace(/\s/g, '') : '';
}

export function checkDigit(prefix) {
  let total = 0;
  for (const [index, character] of [...prefix].entries()) {
    const product = alphabet.indexOf(character) * (index % 2 ? 2 : 1);
    total += Math.floor(product / 36) + product % 36;
  }
  return alphabet[(36 - total % 36) % 36];
}

export function validGstin(value) {
  return patterns.some(pattern => pattern.test(value)) && value[14] === checkDigit(value.slice(0, 14));
}

const toDigit = { O: '0', Q: '0', I: '1', L: '1', Z: '2', S: '5', G: '6', B: '8' };
const toLetter = { 0: 'O', 1: 'I', 2: 'Z', 5: 'S', 6: 'G', 8: 'B' };
const label = /\b(?:GST[\s./-]*(?:IN|NO\.?|NUMBER)|GST)\s*[:#.]?\s*/;

export function scanGstins(text) {
  const candidates = new Map();
  const tokens = /(?<![A-Z0-9])[A-Z0-9]{15}(?![A-Z0-9])/g;
  const add = (value, score) => {
    if (validGstin(value)) candidates.set(value, Math.max(score, candidates.get(value) ?? 0));
  };

  const lines = text.toUpperCase().split(/\r?\n/).map(line => line.trim()).filter(Boolean);
  for (const [index, line] of lines.entries()) {
    const match = label.exec(line);
    for (const [candidate] of line.matchAll(tokens)) add(candidate, match ? 3 : 1);
    if (!match) continue;

    const afterLabel = line.slice(match.index + match[0].length);
    const prefix = (afterLabel || lines[index + 1] || '').match(/^[A-Z0-9][A-Z0-9 \t.-]*/)?.[0];
    const compact = prefix?.replace(/[^A-Z0-9]/g, '') ?? '';
    const candidate = prefix?.match(/^(?:[A-Z0-9][ \t.-]*){14}[A-Z0-9](?![A-Z0-9])/)?.[0]
      ?.replace(/[^A-Z0-9]/g, '');
    if (!candidate || compact.length < 15) continue;

    add(candidate, 3);
    for (const shape of shapes) {
      const corrected = [...candidate].map((character, position) => {
        if (shape[position] === 'D') return toDigit[character] ?? character;
        if (shape[position] === 'L') return toLetter[character] ?? character;
        return character;
      }).join('');
      add(corrected, 2);
    }
  }
  return [...candidates].sort((a, b) => b[1] - a[1]).map(([value]) => value);
}
