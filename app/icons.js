// Ícones de traço, 24×24, e as cores de cada categoria e cartão.
const P = {
  house: 'M4 11l8-7 8 7v8a1 1 0 0 1-1 1h-4v-6H9v6H5a1 1 0 0 1-1-1z', envelope: 'M5 6h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2zM3.5 7.5L12 13.5l8.5-6',
  card: 'M5 5.5h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2zM3 10h18M7 14.5h3', bank: 'M4 9l8-5 8 5zM6 9.5v7M10 9.5v7M14 9.5v7M18 9.5v7M4 20h16',
  plus: 'M12 5v14M5 12h14', check: 'M5 12.5l4.5 4.5L19 7.5', x: 'M6.5 6.5l11 11M17.5 6.5l-11 11', right: 'M9.5 6l6 6-6 6', left: 'M14.5 6l-6 6 6 6', up: 'M12 19V5M6 11l6-6 6 6', swap: 'M7 4v15M3.5 15.5L7 19l3.5-3.5M17 20V5M13.5 8.5L17 5l3.5 3.5',
  search: 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM16 16l4.5 4.5', list: 'M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01', down: 'M12 4v11M7 11l5 5 5-5M5 20h14', warn: 'M12 4l9 16H3zM12 10v4M12 17h.01',
  bolt: 'M13 3L5 14h6l-1 7 8-11h-6z', box: 'M4 8l8-4 8 4v8l-8 4-8-4zM4 8l8 4 8-4M12 12v8', cart: 'M3 4h2l2.5 11h10L20 7H6M9 19.5h.01M16 19.5h.01', fork: 'M8 11v10M5 3v5a3 3 0 0 0 6 0V3M8 3v5M17 21V3c-2.5 1-3.5 4-3.5 8.5H17',
  car: 'M4 12l2-6h12l2 6v5H4zM4 12h16M6 17v2.5M18 17v2.5M7.5 14.5h.01M16.5 14.5h.01', heart: 'M12 20s-7.5-4.6-7.5-10A4.2 4.2 0 0 1 12 7.3 4.2 4.2 0 0 1 19.5 10C19.5 15.4 12 20 12 20z',
  ticket: 'M4 7h16v3a2 2 0 0 0 0 4v3H4v-3a2 2 0 0 0 0-4zM14 7.5v9', shirt: 'M8 4L3 7l2 4 2-1v10h10V10l2 1 2-4-5-3a4 4 0 0 1-8 0z', play: 'M6 5h12a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM10 9v6l5-3z',
  gift: 'M5 11v9h14v-9M3.5 7h17v4h-17zM12 7v13M12 7S10.5 3 8.5 3 6 7 12 7s5.5-4 3.5-4S12 7 12 7z', badge: 'M6 4h12a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM12 12a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM9 16h6',
  book: 'M12 6c-2-1.5-5-2-8-1.5V18c3-.5 6 0 8 1.5 2-1.5 5-2 8-1.5V4.5C17 4 14 4.5 12 6zM12 6v13.5', doc: 'M7 3h7l4 4v14H7zM14 3v4h4M10 12h5M10 16h5', plane: 'M3 12.5L21 4l-6 17-3.5-7zM11.5 14L21 4',
  percent: 'M6 18L18 6M7.5 9.5a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM16.5 18.5a2 2 0 1 0 0-4 2 2 0 0 0 0 4z', split: 'M4 6h16M4 12h10M4 18h5M17 14v6M14 17h6', shield: 'M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z', school: 'M2.5 9.5L12 5l9.5 4.5L12 14zM6.5 11.5V16c3 2.5 8 2.5 11 0v-4.5', tag: 'M4 4h8l8 8-8 8-8-8zM8 8h.01', paw: 'M12 12c-3 0-5 3-5 5.2S9 20 12 20s5-.6 5-2.800S15 12 12 12zM6 10h.01M10 6h.01M14 6h.01M18 10h.01',
};
export const icon = (n) => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${P[n] || P.tag}"/></svg>`;

// Cores dos potes, escurecidas o bastante para o traço branco aparecer.
export const COLOR = { red: '#e5383b', orange: '#e8720c', yellow: '#c98a00', green: '#2a9d4a', mint: '#0d9488', cyan: '#0e87b8', blue: '#1677ff', indigo: '#5856d6', pink: '#e0357a', brown: '#94714d', gray: '#7a7d85' };
export const CATICONS = { house: 'indigo', bolt: 'yellow', box: 'brown', cart: 'green', fork: 'orange', car: 'blue', heart: 'red', ticket: 'pink', shirt: 'cyan', play: 'indigo', gift: 'pink', badge: 'mint', book: 'brown', doc: 'gray', plane: 'cyan', percent: 'red', split: 'orange', shield: 'green', school: 'blue', paw: 'brown', tag: 'gray' };
const BY_ID = { alu: 'house', con: 'bolt', cas: 'box', mer: 'cart', com: 'fork', tra: 'car', sau: 'heart', laz: 'ticket', rou: 'shirt', ass: 'play', pre: 'gift', crm: 'badge', est: 'book', imp: 'bank', car: 'car', irp: 'doc', via: 'plane', jur: 'percent', par: 'split', res: 'shield' };
export function catIcon(id, c) {
  if (c?.icon) return c.icon;
  if (BY_ID[id]) return BY_ID[id];
  const n = (c?.name || '').toLowerCase();
  return /fies|escola|faculd/.test(n) ? 'school' : /carro/.test(n) ? 'car' : /casa|im[oó]vel/.test(n) ? 'house' : /pet|cachorro|gato/.test(n) ? 'paw' : 'tag';
}

const CARDS = [[/nubank|nu\b/, '#8a2be2', '#5b0fa8'], [/ita[uú]/, '#f27a1a', '#c44a00'], [/inter/, '#ff8a1f', '#d45a00'], [/santander|bradesco/, '#e0263c', '#9c0f2b'], [/brasil|\bbb\b/, '#1e5bd8', '#0d2f86'], [/caixa/, '#1b86c9', '#0b4f8a'], [/c6|black/, '#3a3a3f', '#141416'], [/mercado pago/, '#1a86d9', '#0b4f8f'], [/picpay/, '#12a05c', '#0a6238'], [/pagbank/, '#1f9d55', '#0c5c30'], [/sicoob/, '#0b8f86', '#075450'], [/sicredi/, '#3a9b2f', '#1f5e18'], [/\bxp\b/, '#3a3a3f', '#141416']];
const REST = [['#0f8f8a', '#07575a'], ['#3e62d8', '#22348f'], ['#4a4d57', '#22242b']];
export function cardColors(name, i) {
  const hit = CARDS.find(([re]) => re.test(name.toLowerCase()));
  return hit ? [hit[1], hit[2]] : REST[i % REST.length];
}
