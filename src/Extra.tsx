import { useEffect, useState } from 'react'
import { supabase } from './lib/supabase'
import { db } from './lib/db'
import { money } from './lib/finance'
import { tr, lang, setLang } from './lib/i18n'
import type { Transaction } from './types'

// Замени на свои ссылки
const TELEGRAM = 'https://t.me/your_support'
const VK = https://vk.ru/chudo_ezoteriki

type Goal = { id: string; name: string; target_amount: number; current_amount: number }
export function Goals({ userId, currency }: { userId: string; currency: string }) {
  const [list, setList] = useState<Goal[]>([])
  const [name, setName] = useState('')
  const [target, setTarget] = useState('')
  const [add, setAdd] = useState<Record<string, string>>({})
  const [error, setError] = useState('')
  async function load() {
    
    const { data, error } = await db.from('financial_goals').select('id,name,target_amount,current_amount').eq('owner_id', userId).order('created_at')
    if (error) setError(error.message); else setList(data as Goal[])
  }
  useEffect(() => { load() }, [userId])
  async function run(q: PromiseLike<{ error: { message: string } | null }>) {
    const { error } = await q
    setError(error?.message || ''); load()
  }
  function create() {
    if (!name.trim() || !(Number(target) > 0)) return
    run(db.from('financial_goals').insert({ owner_id: userId, name: name.trim(), target_amount: Number(target), currency }))
    setName(''); setTarget('')
  }
  function deposit(g: Goal) {
    const v = Number(add[g.id])
    if (!(v > 0)) return
    run(db.from('financial_goals').update({ current_amount: Number(g.current_amount) + v }).eq('id', g.id))
    setAdd({ ...add, [g.id]: '' })
  }
  return <section>
    <div className="page-title"><div><h1>Цели</h1><p>Копи на важное и следи за прогрессом</p></div></div>
    {error && <p className="chat-error">{error}</p>}
    {list.map(g => {
      const pct = Math.min(100, Math.round(g.current_amount / g.target_amount * 100))
      return <div className="panel goal" key={g.id}>
        <h3>{g.name} · {pct}%</h3>
        <div className="progress"><i style={{ width: `${pct}%` }} /></div>
        <p className="muted">{money(Number(g.current_amount), currency)} из {money(Number(g.target_amount), currency)}</p>
        <div className="row"><input type="number" inputMode="decimal" placeholder="Сумма" value={add[g.id] || ''} onChange={e => setAdd({ ...add, [g.id]: e.target.value })} /><button className="primary" onClick={() => deposit(g)}>Пополнить</button></div>
      </div>
    })}
    <div className="panel goal"><h3>Новая цель</h3>
      <div className="row"><input placeholder="Отпуск" value={name} onChange={e => setName(e.target.value)} /><input type="number" inputMode="decimal" placeholder="Сколько нужно" value={target} onChange={e => setTarget(e.target.value)} /></div>
      <button className="primary full-button" onClick={create}>Создать цель</button>
    </div>
  </section>
}

const scenarios = [
  ['🍔 Еда и кафе', 'Составляй список до магазина', 'Готовь на 2–3 дня вперёд', 'Поставь недельный лимит на кафе и доставку'],
  ['🔁 Подписки', 'Выпиши все регулярные списания', 'Отключи то, чем не пользовался месяц', 'Объедини сервисы в семейный тариф'],
  ['💳 Долги', 'Плати минимум по всем долгам', 'Свободные деньги направляй на самую высокую ставку', 'Не бери новый долг, пока не закрыт дорогой'],
  ['🛟 Подушка', 'Начни с суммы в один месяц расходов', 'Откладывай 10% сразу после зарплаты', 'Держи запас отдельно от повседневных денег'],
]
export function Tips({ transactions, currency }: { transactions: Transaction[]; currency: string }) {
  const month = new Date().toISOString().slice(0, 7)
  const sums: Record<string, number> = {}
  transactions.filter(t => t.type === 'expense' && t.date.startsWith(month)).forEach(t => sums[t.category] = (sums[t.category] || 0) + t.amount)
  const top = Object.entries(sums).sort((a, b) => b[1] - a[1])[0]
  return <section>
    <div className="page-title"><div><h1>{tr('Советы')}</h1><p>Выбери, на чём сосредоточиться</p></div></div>
    {top && <div className="panel goal"><h3>Больше всего уходит: {top[0]}</h3><p className="muted">{money(top[1], currency)} за месяц. Сокращение на 10% сбережёт {money(top[1] * 0.1, currency)}.</p></div>}
    {scenarios.map(([title, ...steps]) => <details className="panel goal" key={title}><summary>{title}</summary><ol>{steps.map(x => <li key={x}>{x}</li>)}</ol></details>)}
  </section>
}

const plans = [['Семья', 'до 4 человек', 499], ['Семья Плюс', 'до 7 человек', 699], ['Семья Мега', 'до 12 человек', 999], ['Без рекламы', 'один аккаунт', 99]] as const
export function Plans() {
  return <section>
    <div className="page-title"><div><h1>Деньги семьи — в одном месте</h1><p>Цены запуска: скидка 50%. Без рекламы и лимита на счета.</p></div></div>
    {plans.map(([name, who, price]) => <div className={`panel plan ${price === 699 ? 'best' : ''}`} key={name}>
      {price === 699 && <span className="pill">Выгодный выбор</span>}
      <h3>{name} · {who}</h3>
      <h2><s>{price * 2 + 1} ₽</s> {price} ₽ <small>/ месяц</small></h2>
      {price === 99 && <p>или 999 ₽ навсегда <s>1999 ₽</s></p>}
      <button className="primary full-button" disabled>Скоро</button>
    </div>)}
  </section>
}

type Props = { email: string; dark: boolean; setDark: (v: boolean) => void; currency: string; setCurrency: (c: string) => void; accounts: { id: string; name: string }[]; addAccount: (n: string) => void; onLogin: () => void; transactions: Transaction[]; onPage: (p: 'debts' | 'plans') => void }
export function SettingsPage({ email, dark, setDark, currency, setCurrency, accounts, addAccount, onLogin, transactions, onPage }: Props) {
  const [name, setName] = useState('')
  function exportCsv() {
    const cell = (v: string | number) => `"${String(v).replace(/^[=+\-@]/, "'$&").replace(/"/g, '""')}"`
    const rows = [['Дата', 'Тип', 'Категория', 'Название', 'Сумма'], ...transactions.map(t => [t.date, t.type === 'income' ? 'Доход' : 'Расход', t.category, t.title, t.amount])]
    const a = document.createElement('a')
    a.href = URL.createObjectURL(new Blob(['\ufeff' + rows.map(r => r.map(cell).join(';')).join('\n')], { type: 'text/csv' }))
    a.download = 'finflow.csv'; a.click()
  }
  return <section>
    <div className="page-title"><div><h1>{tr('Настройки')}</h1><p>{email || tr('Без аккаунта: данные на этом устройстве')}</p></div></div>
    <button className="hero-balance promo" onClick={() => onPage('plans')}>✨ {tr('Тарифы со скидкой 50%')}</button>
    <div className="panel goal">
      <label className="form-label">{tr('Язык')}<select value={lang} onChange={e => setLang(e.target.value)}><option value="ru">Русский</option><option value="en">English</option></select></label>
      <label className="form-label">{tr('Валюта')}<select value={currency} onChange={e => setCurrency(e.target.value)}>{['RUB', 'USD', 'EUR', 'KZT', 'BYN', 'UAH', 'GBP', 'CNY'].map(c => <option key={c}>{c}</option>)}</select></label>
    </div>
    <div className="panel goal"><h3>{tr('Счета')} {accounts.length}/3</h3>{accounts.map(a => <p key={a.id}>💼 {a.name}</p>)}
      {accounts.length < 3 && <div className="row"><input value={name} onChange={e => setName(e.target.value)} placeholder={tr('Новый счёт')} /><button className="primary" onClick={() => { if (name.trim()) { addAccount(name.trim()); setName('') } }}>+</button></div>}
    </div>
    <div className="menu">
      <button onClick={() => onPage('debts')}>💳 {tr('Кредиты')}</button>
      <button onClick={() => setDark(!dark)}>🌓 {tr('Сменить тему')}</button>
      <button onClick={exportCsv}>📄 CSV</button>
      <button onClick={() => email ? supabase?.auth.signOut() : onLogin()}>👤 {tr(email ? 'Выйти' : 'Войти или зарегистрироваться')}</button>
    </div>
    <h3>{tr('Поддержка')}</h3>
    <div className="row"><a className="social tg" href={TELEGRAM} target="_blank" rel="noreferrer">✈ Telegram</a><a className="social vk" href={VK} target="_blank" rel="noreferrer">VK ВКонтакте</a></div>
  </section>
}
