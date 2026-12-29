// The original program unit. Its behavior is recorded into ../../cases.jsonl
// by record.mjs; it stays in the repository as the reference for the port.

export function pageWindow(total, page, perPage) {
  if (perPage <= 0) throw new RangeError('perPage must be positive');
  if (page < 1) throw new RangeError('page must be >= 1');
  const pages = Math.ceil(total / perPage);
  const start = Math.min((page - 1) * perPage, total);
  const end = Math.min(start + perPage, total);
  return { start, end, pages };
}
