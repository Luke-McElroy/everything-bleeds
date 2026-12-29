// Records what original/paginate.mjs does on the chosen inputs and writes
// ../cases.jsonl. Run from anywhere: node original/record.mjs
//
// Every line is one case: { id, fn, args, ok } or { id, fn, args, error }.
// cases.jsonl is the ground truth for the port; do not edit it by hand.
// To add a case, add its input below and run this script again.

import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { pageWindow } from './paginate.mjs';

const inputs = [
  { id: '01', args: [10, 1, 3], note: 'first page' },
  { id: '02', args: [10, 2, 3], note: 'middle page' },
  { id: '03', args: [10, 4, 3], note: 'last page, partial' },
  { id: '04', args: [10, 9, 3], note: 'page past the end clamps' },
  { id: '05', args: [10, 0, 3], note: 'page below one throws' },
  { id: '06', args: [9, 3, 3], note: 'exact multiple' },
  { id: '07', args: [1, 1, 25], note: 'one item, page larger than total' },
  { id: '08', args: [0, 1, 3], note: 'empty list has zero pages' },
  { id: '09', args: [10, 1, 0], note: 'perPage zero throws' },
  { id: '10', args: [7, 2, 2], note: 'odd total' },
  { id: '11', args: [5, 0, 0], note: 'both invalid: perPage is checked first' },
  { id: '12', args: [100, 2, 100], note: 'page two of a full first page' },
];

const lines = inputs.map(({ id, args, note }) => {
  try {
    return JSON.stringify({ id, fn: 'page_window', args, ok: pageWindow(...args), note });
  } catch (e) {
    return JSON.stringify({ id, fn: 'page_window', args, error: `${e.name}: ${e.message}`, note });
  }
});

const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'cases.jsonl');
writeFileSync(out, lines.join('\n') + '\n');
console.log(`wrote ${lines.length} cases to ${out}`);
