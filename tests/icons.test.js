import test from 'node:test';
import assert from 'node:assert/strict';
import { CATICONS, COLOR, catIcon, icon, suggestIcon } from '../app/icons.js';

test('8 novos ícones existem em app/icons.js com cores certas e geram SVG válido', () => {
  const expected = {
    drop: 'cyan',
    flame: 'orange',
    phone: 'blue',
    bag: 'red',
    cup: 'brown',
    pill: 'red',
    scissors: 'pink',
    people: 'mint',
  };
  for (const [key, color] of Object.entries(expected)) {
    assert.equal(CATICONS[key], color, `cor de ${key}`);
    assert.ok(COLOR[color], `hex de ${color}`);
    const svg = icon(key);
    assert.ok(svg.startsWith('<svg') && svg.includes('<path d="M'), `svg de ${key}`);
  }
  assert.equal(CATICONS.bank, 'teal');
  assert.ok(COLOR.teal);
  assert.equal(Object.keys(CATICONS).length, 30);
  assert.equal(Object.keys(CATICONS).at(-1), 'tag');
});

test('sugestão de ícone pelo nome na web evita falsos positivos e só usa tag quando nada combina', () => {
  assert.equal(suggestIcon('Água'), 'drop');
  assert.equal(suggestIcon('Gás de cozinha'), 'flame');
  assert.equal(suggestIcon('Gasolina'), 'car');
  assert.equal(suggestIcon('Gastos diversos'), 'tag');
  assert.equal(suggestIcon('Celular'), 'phone');
  assert.equal(suggestIcon('Internet fibra'), 'phone');
  assert.equal(suggestIcon('Compras online'), 'bag');
  assert.equal(suggestIcon('Café da manhã'), 'cup');
  assert.equal(suggestIcon('Farmácia'), 'pill');
  assert.equal(suggestIcon('Barbeiro'), 'scissors');
  assert.equal(suggestIcon('Família'), 'people');
  assert.equal(suggestIcon('XYZ aleatório'), 'tag');

  assert.equal(catIcon('novo1', { name: 'Água' }), 'drop');
  assert.equal(catIcon('novo2', { name: 'Água', icon: 'invalido' }), 'drop');
  assert.equal(catIcon('novo3', { name: 'Qualquer', icon: 'cup' }), 'cup');
});
