import { supabase } from './supabase'
// Локальная база для режима без аккаунта, с тем же интерфейсом, что у Supabase
type Row = Record<string, any>
const read = (t: string): Row[] => JSON.parse(localStorage.getItem('ff_' + t) || '[]')
function from(table: string) {
  const filters: [string, any][] = []
  let op = 'select', body: Row = {}, one = false, desc = false
  const run = () => {
    let rows = read(table)
    const match = (r: Row) => filters.every(([k, v]) => (r[k] ?? null) === v)
    let out: Row[]
    if (op === 'insert' || op === 'upsert') {
      const row = { id: crypto.randomUUID(), created_at: new Date().toISOString(), archived: false, current_amount: 0, category_id: null, ...body }
      rows = [...rows.filter(r => r.id !== row.id), row]; out = [row]
    } else if (op === 'update') { rows = rows.map(r => match(r) ? { ...r, ...body } : r); out = rows.filter(match) }
    else if (op === 'delete') { out = []; rows = rows.filter(r => !match(r)) }
    else {
      out = rows.filter(match)
      if (desc) out.reverse()
      if (table === 'transactions') out = out.map(r => ({ ...r, categories: read('categories').find(c => c.id === r.category_id), accounts: read('accounts').find(a => a.id === r.account_id) }))
    }
    if (op !== 'select') localStorage.setItem('ff_' + table, JSON.stringify(rows))
    return { data: one ? out[0] ?? null : out, error: null }
  }
  const q: any = {
    select: () => q, limit: () => q,
    order: (_: string, o?: { ascending: boolean }) => { desc = o?.ascending === false; return q },
    eq: (k: string, v: any) => { filters.push([k, v]); return q },
    single: () => { one = true; return q },
    delete: () => { op = 'delete'; return q },
    then: (ok: any, fail: any) => Promise.resolve().then(run).then(ok, fail),
  }
  q.is = q.eq; q.maybeSingle = q.single
  for (const name of ['insert', 'update', 'upsert']) q[name] = (b: Row) => { op = name; body = b; return q }
  return q
}
const local: any = { from }
export let db: any = local
export const setCloud = (on: boolean) => { db = on && supabase ? supabase : local }
