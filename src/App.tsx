
import { useMemo, useState, useEffect } from 'react'

import {
  LayoutDashboard, ArrowLeftRight, ChartNoAxesCombined, CreditCard, Sparkles,
  Plus, Sun, Moon, Wallet, TrendingUp, TrendingDown, ChevronRight, Search,
  Bell, Users, Target, Settings, X, ArrowUpRight, ArrowDownRight, Bot, PiggyBank
} from 'lucide-react'

import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis } from 'recharts'
import { categories } from './data/demo'
import { annuityPayment, debtAvalanche, debtSnowball, money } from './lib/finance'
import type { Debt, Transaction, TxType } from './types'
import { supabase, supabaseConfigured } from './lib/supabase'
import type { Session } from '@supabase/supabase-js'

type Page = 'home' | 'transactions' | 'analytics' | 'debts' | 'assistant'

const nav = [
  { id: 'home' as Page, label: 'Главная', icon: LayoutDashboard },
  { id: 'transactions' as Page, label: 'Операции', icon: ArrowLeftRight },
  { id: 'analytics' as Page, label: 'Аналитика', icon: ChartNoAxesCombined },
  { id: 'debts' as Page, label: 'Кредиты', icon: CreditCard },
  { id: 'assistant' as Page, label: 'ИИ-помощник', icon: Sparkles }
]

const fmtDate = (s: string) =>
  new Date(s + 'T12:00:00').toLocaleDateString('ru-RU', {
    day: 'numeric',
    month: 'short'
  })

export default function App() {
  const [session, setSession] = useState<Session | null>(null)
  const [authReady, setAuthReady] = useState(false)

  useEffect(() => {
    if (!supabase) {
      setAuthReady(true)
      return
    }

    supabase.auth.getSession().then(({ data }) => {
      setSession(data.session)
      setAuthReady(true)
    })

    const { data: listener } = supabase.auth.onAuthStateChange((_event, next) => {
      setSession(next)
    })

    return () => listener.subscription.unsubscribe()
  }, [])

  if (!supabaseConfigured) return <AuthNotice />

  if (!authReady) {
    return <div className="auth-screen"><div className="auth-card">Загружаем FinFlow…</div></div>
  }

  if (!session) return <AuthScreen />

  return <AppMain userId={session.user.id} email={session.user.email || ''} />
}

function AuthScreen() {
  const [mode, setMode] = useState<'login' | 'signup'>('signup')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [message, setMessage] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit() {
    if (!supabase || !email.trim() || password.length < 6) {
      setMessage('Укажи email и пароль минимум из 6 символов.')
      return
    }

    setBusy(true)
    setMessage('')

    const result = mode === 'signup'
      ? await supabase.auth.signUp({ email: email.trim(), password })
      : await supabase.auth.signInWithPassword({ email: email.trim(), password })

    setBusy(false)

    setMessage(
      result.error?.message ||
      (mode === 'signup'
        ? 'Аккаунт создан. Если включено подтверждение email — проверь почту.'
        : 'Входим…')
    )
  }

  return (
    <div className="auth-screen">
      <div className="auth-card">
        <div className="brand-mark"><Wallet size={23} /></div>
        <h1>FinFlow</h1>
        <p>Твои деньги — под контролем</p>

        <div className="segmented full">
          <button className={mode === 'signup' ? 'selected' : ''} onClick={() => setMode('signup')}>Регистрация</button>
          <button className={mode === 'login' ? 'selected' : ''} onClick={() => setMode('login')}>Вход</button>
        </div>

        <label className="form-label">
          Email
          <input type="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="you@example.com" />
        </label>

        <label className="form-label">
          Пароль
          <input type="password" value={password} onChange={e => setPassword(e.target.value)} placeholder="Минимум 6 символов" />
        </label>

        <button className="primary full-button" disabled={busy} onClick={submit}>
          {busy ? 'Подождите…' : mode === 'signup' ? 'Создать аккаунт' : 'Войти'}
        </button>

        {message && <p className="auth-message">{message}</p>}
        <small>Данные хранятся в твоём защищённом аккаунте.</small>
      </div>
    </div>
  )
}

function AuthNotice() {
  return (
    <div className="auth-screen">
      <div className="auth-card">
        <h1>Нужно подключить Supabase</h1>
        <p>Добавь VITE_SUPABASE_URL и VITE_SUPABASE_ANON_KEY в переменные окружения Vercel и пересобери проект.</p>
      </div>
    </div>
  )
}

function AppMain({ userId, email }: { userId: string; email: string }) {
  const [page, setPage] = useState<Page>('home')
  const [dark, setDark] = useState(true)
  const [transactions, setTransactions] = useState<Transaction[]>([])
  const [debts, setDebts] = useState<Debt[]>([])
  const [monthlyBudget, setMonthlyBudget] = useState(0)
  const [budgetId, setBudgetId] = useState<string | null>(null)
  const [accountId, setAccountId] = useState<string | null>(null)
  const [dbReady, setDbReady] = useState(false)
  const [dbError, setDbError] = useState('')

  useEffect(() => {
    let active = true

    async function load() {
      if (!supabase) return

      const { error: profileError } = await supabase
        .from('profiles')
        .upsert(
          { id: userId, display_name: email.split('@')[0] },
          { onConflict: 'id' }
        )

      if (profileError) {
        if (active) {
          setDbError(profileError.message)
          setDbReady(true)
        }
        return
      }

      let { data: account } = await supabase
        .from('accounts')
        .select('id')
        .eq('owner_id', userId)
        .eq('archived', false)
        .limit(1)
        .maybeSingle()

      if (!account) {
        const created = await supabase
          .from('accounts')
          .insert({
            owner_id: userId,
            name: 'Основной счёт',
            currency: 'RUB'
          })
          .select('id')
          .single()

        if (created.error) {
          if (active) {
            setDbError(created.error.message)
            setDbReady(true)
          }
          return
        }

        account = created.data
      }

      if (!account?.id) {
        if (active) {
          setDbError('Не удалось создать или загрузить основной счёт')
          setDbReady(true)
        }
        return
      }

      const { data, error } = await supabase
        .from('transactions')
        .select('id,title,amount,transaction_type,occurred_at,categories(name),accounts(name)')
        .eq('owner_id', userId)
        .order('occurred_at', { ascending: false })
        .limit(300)

      const debtResult = await supabase
        .from('debts')
        .select('id,name,balance,annual_rate,minimum_payment,due_day')
        .eq('owner_id', userId)
        .order('created_at', { ascending: false })

      const budgetResult = await supabase
        .from('budgets')
        .select('id,amount')
        .eq('owner_id', userId)
        .is('category_id', null)
        .eq('period', 'monthly')
        .order('created_at', { ascending: false })
        .limit(1)
        .maybeSingle()

      if (!active) return

      if (debtResult.error) setDbError(debtResult.error.message)

      if (budgetResult.data) {
        setBudgetId(budgetResult.data.id)
        setMonthlyBudget(Number(budgetResult.data.amount))
      }

      setDebts((debtResult.data || []).map((d: any) => ({
        id: d.id,
        name: d.name,
        balance: Number(d.balance),
        rate: Number(d.annual_rate),
        payment: Number(d.minimum_payment),
        dueDay: d.due_day || 1
      })))

      if (error) setDbError(error.message)

      setAccountId(account.id)

      setTransactions((data || []).map((r: any) => ({
        id: r.id,
        title: r.title,
        amount: Number(r.amount),
        type: r.transaction_type === 'income' ? 'income' : 'expense',
        date: r.occurred_at,
        category: r.categories?.name || 'Другое',
        account: r.accounts?.name || 'Основной счёт'
      })))

      setDbReady(true)
    }

    load()

    return () => {
      active = false
    }
  }, [userId, email])

  const [modal, setModal] = useState(false)
  const [debtModal, setDebtModal] = useState(false)
  const [budgetModal, setBudgetModal] = useState(false)
  const [budgetAmount, setBudgetAmount] = useState('')
  const [debtName, setDebtName] = useState('')
  const [debtBalance, setDebtBalance] = useState('')
  const [debtRate, setDebtRate] = useState('')
  const [debtPayment, setDebtPayment] = useState('')
  const [debtDueDay, setDebtDueDay] = useState('15')
  const [filter, setFilter] = useState<'all' | TxType>('all')
  const [query, setQuery] = useState('')
  const [type, setType] = useState<TxType>('expense')
  const [amount, setAmount] = useState('')
  const [title, setTitle] = useState('')
  const [category, setCategory] = useState('Продукты')
  const [currency, setCurrency] = useState('RUB')
  const [calcPrincipal, setCalcPrincipal] = useState('1000000')
  const [calcRate, setCalcRate] = useState('16')
  const [calcMonths, setCalcMonths] = useState('60')

  const currentMonth = new Date().toISOString().slice(0, 7)

  const income = useMemo(
    () => transactions
      .filter(t => t.type === 'income' && t.date.slice(0, 7) === currentMonth)
      .reduce((s, t) => s + t.amount, 0),
    [transactions, currentMonth]
  )

  const expense = useMemo(
    () => transactions
      .filter(t => t.type === 'expense' && t.date.slice(0, 7) === currentMonth)
      .reduce((s, t) => s + t.amount, 0),
    [transactions, currentMonth]
  )

  const balance = useMemo(
    () => transactions.reduce((s, t) => s + (t.type === 'income' ? t.amount : -t.amount), 0),
    [transactions]
  )

  const filtered = transactions.filter(
    t => (filter === 'all' || t.type === filter) &&
      (t.title + t.category).toLowerCase().includes(query.toLowerCase())
  )

  const payment = annuityPayment(Number(calcPrincipal), Number(calcRate), Number(calcMonths))

  async function saveBudget() {
    if (!supabase || Number(budgetAmount) <= 0) return

    const payload = {
      owner_id: userId,
      name: 'Общий бюджет',
      amount: Number(budgetAmount),
      currency,
      period: 'monthly',
      starts_on: new Date().toISOString().slice(0, 10)
    }

    const result = budgetId
      ? await supabase.from('budgets').update(payload).eq('id', budgetId).select('id').single()
      : await supabase.from('budgets').insert(payload).select('id').single()

    if (result.error) {
      setDbError(result.error.message)
      return
    }

    setBudgetId(result.data.id)
    setMonthlyBudget(Number(budgetAmount))
    setBudgetModal(false)
  }

  async function addDebt() {
    if (!supabase || !debtName.trim() || Number(debtBalance) <= 0) return

    const { data, error } = await supabase
      .from('debts')
      .insert({
        owner_id: userId,
        name: debtName.trim(),
        principal: Number(debtBalance),
        balance: Number(debtBalance),
        annual_rate: Number(debtRate) || 0,
        minimum_payment: Number(debtPayment) || 0,
        due_day: Number(debtDueDay) || null
      })
      .select('id')
      .single()

    if (error) {
      setDbError(error.message)
      return
    }

    setDebts([{
      id: data.id,
      name: debtName.trim(),
      balance: Number(debtBalance),
      rate: Number(debtRate) || 0,
      payment: Number(debtPayment) || 0,
      dueDay: Number(debtDueDay) || 1
    }, ...debts])

    setDebtName('')
    setDebtBalance('')
    setDebtRate('')
    setDebtPayment('')
    setDebtModal(false)
  }

  async function addTransaction() {
    if (!title.trim() || Number(amount) <= 0 || !supabase || !accountId) return

    const { data: cat } = await supabase
      .from('categories')
      .select('id')
      .eq('owner_id', userId)
      .eq('name', category)
      .eq('transaction_type', type)
      .maybeSingle()

    let categoryId = cat?.id

    if (!categoryId) {
      const created = await supabase
        .from('categories')
        .insert({
          owner_id: userId,
          name: category,
          transaction_type: type,
          icon: '✨',
          color: '#927df5'
        })
        .select('id')
        .single()

      categoryId = created.data?.id
    }

    const date = new Date().toISOString().slice(0, 10)

    const { data, error } = await supabase
      .from('transactions')
      .insert({
        owner_id: userId,
        account_id: accountId,
        category_id: categoryId || null,
        title: title.trim(),
        amount: Number(amount),
        currency,
        transaction_type: type,
        occurred_at: date
      })
      .select('id')
      .single()

    if (error) {
      setDbError(error.message)
      return
    }

    setTransactions([{
      id: data.id,
      title,
      category,
      amount: Number(amount),
      type,
      date,
      account: 'Основной счёт'
    }, ...transactions])

    setTitle('')
    setAmount('')
    setModal(false)
    setPage('transactions')
  }

  return (
    <div className={dark ? 'app dark' : 'app light'}>
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark"><Wallet size={21} /></div>
          <div><b>Финансы</b><small>Управляй деньгами</small></div>
        </div>

        <div className="workspace">
          <div className="avatar">А</div>
          <div><b>Мой бюджет</b><small>Личный аккаунт</small></div>
          <ChevronRight size={16} />
        </div>

        <div className="nav-caption">МЕНЮ</div>

        <nav>
          {nav.map(item => (
            <button
              key={item.id}
              className={page === item.id ? 'nav-item active' : 'nav-item'}
              onClick={() => setPage(item.id)}
            >
              <item.icon size={19} />
              <span>{item.label}</span>
              {item.id === 'assistant' && <i>NEW</i>}
            </button>
          ))}
        </nav>

        <div className="sidebar-bottom">
          <div className="family-card">
            <div className="family-icon"><Users size={18} /></div>
            <b>Семейный бюджет</b>
            <p>Ведите финансы вместе с близкими</p>
            <button disabled title="Семейный режим появится в следующем обновлении">
              Семейный режим — скоро
            </button>
          </div>

          <button className="nav-item">
            <Settings size={19} />
            <span>Настройки</span>
          </button>

          <div className="profile">
            <div className="avatar">{email.slice(0, 1).toUpperCase()}</div>
            <div><b>{email.split('@')[0]}</b><small>Личный аккаунт</small></div>
            <button onClick={() => supabase?.auth.signOut()}>Выйти</button>
            <button onClick={() => setDark(!dark)} aria-label="Тема">
              {dark ? <Sun size={18} /> : <Moon size={18} />}
            </button>
          </div>
        </div>
      </aside>

      <main className="main">
        <header className="topbar">
          <div className="mobile-brand">
            <div className="brand-mark"><Wallet size={18} /></div>
            <b>Финансы</b>
          </div>
          <div className="breadcrumb">
            Мой бюджет <span>/</span> {nav.find(n => n.id === page)?.label}
          </div>
          <div className="top-actions">
            <button className="icon-btn" onClick={() => setDark(!dark)}>
              {dark ? <Sun size={18} /> : <Moon size={18} />}
            </button>
            <button className="icon-btn"><Bell size={18} /></button>
            <div className="avatar small">А</div>
          </div>
        </header>

        <div className="content">
          {dbError && <div className="panel" style={{ marginBottom: 16 }}>Ошибка синхронизации: {dbError}</div>}
          {!dbReady && <div className="panel" style={{ marginBottom: 16 }}>Подключаем твой финансовый аккаунт…</div>}

          {page === 'home' && (
            <Home
              income={income}
              expense={expense}
              balance={balance}
              currency={currency}
              transactions={transactions}
              monthlyBudget={monthlyBudget}
              onBudget={() => {
                setBudgetAmount(String(monthlyBudget || ''))
                setBudgetModal(true)
              }}
              onAdd={() => setModal(true)}
              onPage={setPage}
            />
          )}

          {page === 'transactions' && (
            <section>
              <PageTitle
                title="Операции"
                sub="Все поступления и расходы в одном месте"
                action={<button className="primary" onClick={() => setModal(true)}><Plus size={17} /> Добавить операцию</button>}
              />
              <div className="panel">
                <div className="toolbar">
                  <div className="search">
                    <Search size={17} />
                    <input placeholder="Поиск операций..." value={query} onChange={e => setQuery(e.target.value)} />
                  </div>
                  <div className="segmented">
                    {(['all', 'income', 'expense'] as const).map(f => (
                      <button key={f} className={filter === f ? 'selected' : ''} onClick={() => setFilter(f)}>
                        {f === 'all' ? 'Все' : f === 'income' ? 'Доходы' : 'Расходы'}
                      </button>
                    ))}
                  </div>
                </div>
                <TransactionList items={filtered} currency={currency} />
              </div>
            </section>
          )}

          {page === 'analytics' && (
            <section>
              <PageTitle title="Аналитика" sub="Понимай, куда уходят деньги и как меняется бюджет" />
              <div className="stats-grid">
                <Stat label="Доходы" value={money(income, currency)} icon={<TrendingUp />} tone="green" />
                <Stat label="Расходы" value={money(expense, currency)} icon={<TrendingDown />} tone="red" />
                <Stat label="Сбережения" value={money(balance, currency)} icon={<PiggyBank />} tone="purple" />
              </div>
              <div className="panel chart-panel">
                <div className="panel-head"><div><h3>Движение средств</h3><p>Фактические операции за последние 7 дней</p></div><span className="pill">7 дней</span></div>
                <ChartBlock transactions={transactions} />
              </div>
              <div className="panel">
                <h3>Расходы по категориям</h3>
                <CategoryBreakdown transactions={transactions} currency={currency} />
              </div>
            </section>
          )}

          {page === 'debts' && (
            <section>
              <PageTitle
                title="Кредиты и долги"
                sub="Контролируй обязательства и выбирай стратегию погашения"
                action={<button className="primary" onClick={() => setDebtModal(true)}><Plus size={16} /> Добавить долг</button>}
              />
              <div className="debt-summary">
                <div>
                  <small>Общий остаток долга</small>
                  <h2>{money(debts.reduce((s, d) => s + d.balance, 0), currency)}</h2>
                  <span>{debts.length} активных обязательств</span>
                </div>
                <div className="debt-icon"><CreditCard size={28} /></div>
              </div>
              <div className="debt-grid">
                {debts.map(d => (
                  <div className="panel debt-card" key={d.id}>
                    <div className="debt-top"><div className="debt-icon"><CreditCard size={20} /></div><span className="pill">Платёж {d.dueDay}-го</span></div>
                    <h3>{d.name}</h3>
                    <h2>{money(d.balance, currency)}</h2>
                    <div className="debt-meta">
                      <span>Ставка <b>{d.rate}%</b></span>
                      <span>Платёж <b>{money(d.payment, currency)}</b></span>
                    </div>
                  </div>
                ))}
              </div>
              <div className="panel">
                <h3>Калькулятор кредита</h3>
                <p className="muted">Рассчитай ежемесячный аннуитетный платёж</p>
                <div className="calc-grid">
                  <Field label="Сумма кредита" value={calcPrincipal} onChange={setCalcPrincipal} />
                  <Field label="Ставка, % годовых" value={calcRate} onChange={setCalcRate} />
                  <Field label="Срок, месяцев" value={calcMonths} onChange={setCalcMonths} />
                </div>
                <div className="calc-result"><span>Ежемесячный платёж</span><strong>{money(payment, currency)}</strong></div>
                <div className="strategy">
                  <div><b>Как быстрее закрыть долги?</b><p>«Лавина» — сначала самый высокий процент. «Снежный ком» — сначала самый маленький долг.</p></div>
                  <div className="strategy-tags">
                    <span>Лавина: {debtAvalanche(debts).map(d => d.name).join(' → ')}</span>
                    <span>Снежный ком: {debtSnowball(debts).map(d => d.name).join(' → ')}</span>
                  </div>
                </div>
              </div>
            </section>
          )}

          {page === 'assistant' && <AssistantPanel transactions={transactions} />}
        </div>
      </main>

      {budgetModal && (
        <div className="overlay" onClick={() => setBudgetModal(false)}>
          <div className="modal" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <div><h2>Бюджет месяца</h2><p>Общий лимит расходов</p></div>
              <button className="icon-btn" onClick={() => setBudgetModal(false)}><X /></button>
            </div>
            <label className="form-label">
              Сумма лимита
              <input type="number" inputMode="decimal" value={budgetAmount} onChange={e => setBudgetAmount(e.target.value)} placeholder="60000" />
            </label>
            <button className="primary full-button" onClick={saveBudget}>Сохранить бюджет</button>
          </div>
        </div>
      )}

      {debtModal && (
        <div className="overlay" onClick={() => setDebtModal(false)}>
          <div className="modal" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <div><h2>Новое обязательство</h2><p>Кредит, ипотека или долг</p></div>
              <button className="icon-btn" onClick={() => setDebtModal(false)}><X /></button>
            </div>
            <label className="form-label">Название<input value={debtName} onChange={e => setDebtName(e.target.value)} placeholder="Например, ипотека" /></label>
            <label className="form-label">Остаток долга<input type="number" value={debtBalance} onChange={e => setDebtBalance(e.target.value)} placeholder="500000" /></label>
            <div className="calc-grid">
              <Field label="Ставка, %" value={debtRate} onChange={setDebtRate} />
              <Field label="Платёж в месяц" value={debtPayment} onChange={setDebtPayment} />
              <Field label="День платежа" value={debtDueDay} onChange={setDebtDueDay} />
            </div>
            <button className="primary full-button" onClick={addDebt}>Сохранить долг</button>
          </div>
        </div>
      )}

      {modal && (
        <div className="overlay" onClick={() => setModal(false)}>
          <div className="modal" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <div><h2>Новая операция</h2><p>Добавь доход или расход</p></div>
              <button className="icon-btn" onClick={() => setModal(false)}><X /></button>
            </div>
            <div className="segmented full">
              <button className={type === 'expense' ? 'selected' : ''} onClick={() => { setType('expense'); setCategory('Продукты') }}>Расход</button>
              <button className={type === 'income' ? 'selected' : ''} onClick={() => { setType('income'); setCategory('Зарплата') }}>Доход</button>
            </div>
            <label className="form-label">Название<input value={title} onChange={e => setTitle(e.target.value)} placeholder="Например, продукты" /></label>
            <label className="form-label">Сумма<input type="number" inputMode="decimal" value={amount} onChange={e => setAmount(e.target.value)} placeholder="0" /></label>
            <label className="form-label">
              Категория
              <select value={category} onChange={e => setCategory(e.target.value)}>
                {categories.filter(c => c.type === type).map(c => <option key={c.name}>{c.name}</option>)}
              </select>
            </label>
            <button className="primary full-button" onClick={addTransaction}>Сохранить операцию</button>
          </div>
        </div>
      )}
    </div>
  )
}

function Home({
  income,
  expense,
  balance,
  currency,
  transactions,
  monthlyBudget,
  onBudget,
  onAdd,
  onPage
}: {
  income: number
  expense: number
  balance: number
  currency: string
  transactions: Transaction[]
  monthlyBudget: number
  onBudget: () => void
  onAdd: () => void
  onPage: (p: Page) => void
}) {
  return (
    <section>
      <div className="welcome">
        <div>
          <span className="eyebrow">{new Date().toLocaleDateString('ru-RU', { weekday: 'long', day: 'numeric', month: 'long' })}</span>
          <h1>Финансовая картина</h1>
          <p>Вот что происходит с твоими деньгами сегодня.</p>
        </div>
        <button className="primary" onClick={onAdd}><Plus size={17} /> Новая операция</button>
      </div>

      <div className="hero-balance">
        <div className="balance-top"><span>Общий баланс</span><span className="pill translucent"><span className="live-dot" /> Все счета</span></div>
        <h2>{money(balance, currency)}</h2>
        <div className="balance-bottom">
          <div><span>Доходы</span><b><ArrowDownRight size={16} />{money(income, currency)}</b></div>
          <div><span>Расходы</span><b><ArrowUpRight size={16} />{money(expense, currency)}</b></div>
          <div className="balance-decoration"><Wallet size={84} /></div>
        </div>
      </div>

      <div className="stats-grid">
        <Stat label="Доходы за период" value={money(income, currency)} icon={<TrendingUp />} tone="green" />
        <Stat label="Расходы за период" value={money(expense, currency)} icon={<TrendingDown />} tone="red" />
        <Stat label="Накопления" value={money(Math.max(0, balance), currency)} icon={<Target />} tone="purple" />
      </div>

      <div className="home-grid">
        <div className="panel chart-panel">
          <div className="panel-head">
            <div><h3>Движение средств</h3><p>Доходы и расходы за неделю</p></div>
            <button className="text-btn" onClick={() => onPage('analytics')}>Подробнее <ChevronRight size={15} /></button>
          </div>
          <ChartBlock transactions={transactions} />
        </div>

        <div className="panel budget-panel">
          <div className="panel-head">
            <div><h3>Бюджет месяца</h3><p>Лимиты расходов</p></div>
            <button className="text-btn" onClick={onBudget}>
              {monthlyBudget ? 'Изменить лимит' : 'Задать лимит'}
            </button>
          </div>

          <div className="budget-number">
            <b>{money(expense, currency)}</b>
            <span>{monthlyBudget ? `из ${money(monthlyBudget, currency)}` : 'лимит не задан'}</span>
          </div>

          <div className="progress">
            <i style={{ width: `${monthlyBudget ? Math.min(100, expense / monthlyBudget * 100) : 0}%` }} />
          </div>

          <div className="budget-foot">
            <span>{monthlyBudget ? 'Использовано' : 'Установи лимит расходов'}</span>
            <b>{monthlyBudget ? `${Math.round(expense / monthlyBudget * 100)}%` : '—'}</b>
          </div>

          <div className="budget-tip">
            <Sparkles size={16} />
            <span>Следи за лимитами, чтобы не выйти за рамки плана.</span>
          </div>
        </div>
      </div>

      <div className="panel">
        <div className="panel-head">
          <div><h3>Последние операции</h3><p>Недавняя активность по счетам</p></div>
          <button className="text-btn" onClick={() => onPage('transactions')}>Все операции <ChevronRight size={15} /></button>
        </div>
        <TransactionList items={transactions.slice(0, 5)} currency={currency} />
      </div>
    </section>
  )
}

function PageTitle({ title, sub, action }: { title: string; sub: string; action?: React.ReactNode }) {
  return <div className="page-title"><div><h1>{title}</h1><p>{sub}</p></div>{action}</div>
}

function Stat({ label, value, icon, tone }: { label: string; value: string; icon: React.ReactNode; tone: string }) {
  return <div className="stat-card"><div className="stat-top"><span>{label}</span><div className={`stat-icon ${tone}`}>{icon}</div></div><strong>{value}</strong><small><span className="positive">↗</span> За текущий месяц</small></div>
}

function ChartBlock({ transactions }: { transactions: Transaction[] }) {
  const data = Array.from({ length: 7 }, (_, i) => {
    const d = new Date()
    d.setDate(d.getDate() - (6 - i))
    const key = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

    return {
      day: d.toLocaleDateString('ru-RU', { weekday: 'short' }),
      income: transactions.filter(t => t.date === key && t.type === 'income').reduce((a, t) => a + t.amount, 0),
      expense: transactions.filter(t => t.date === key && t.type === 'expense').reduce((a, t) => a + t.amount, 0)
    }
  })

  return (
    <div className="chart">
      <ResponsiveContainer width="100%" height="100%">
        <BarChart data={data} barGap={5}>
          <CartesianGrid strokeDasharray="3 3" vertical={false} stroke="var(--line)" />
          <XAxis dataKey="day" axisLine={false} tickLine={false} tick={{ fill: 'var(--muted)', fontSize: 12 }} />
          <Tooltip cursor={{ fill: 'var(--hover)' }} formatter={(v: number) => money(v)} />
          <Bar dataKey="income" name="Доходы" fill="#36C995" radius={[5, 5, 0, 0]} maxBarSize={18} />
          <Bar dataKey="expense" name="Расходы" fill="#8B7CF6" radius={[5, 5, 0, 0]} maxBarSize={18} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  )
}

function TransactionList({ items, currency }: { items: Transaction[]; currency: string }) {
  return (
    <div className="transactions">
      {items.map(t => (
        <div className="transaction" key={t.id}>
          <div className={`tx-icon ${t.type}`}>
            {categories.find(c => c.name === t.category)?.icon || '💳'}
          </div>
          <div className="tx-info"><b>{t.title}</b><span>{t.category} · {fmtDate(t.date)}</span></div>
          <strong className={t.type === 'income' ? 'positive' : 'negative'}>
            {t.type === 'income' ? '+' : '−'}{money(t.amount, currency)}
          </strong>
        </div>
      ))}
    </div>
  )
}

function CategoryBreakdown({ transactions, currency }: { transactions: Transaction[]; currency: string }) {
  const total = transactions.filter(t => t.type === 'expense').reduce((s, t) => s + t.amount, 0) || 1

  return (
    <div className="category-list">
      {categories.filter(c => c.type === 'expense').map(c => {
        const val = transactions
          .filter(t => t.category === c.name && t.type === 'expense')
          .reduce((s, t) => s + t.amount, 0)

        return (
          <div className="category-row" key={c.name}>
            <span>{c.icon} {c.name}</span>
            <div className="category-bar"><i style={{ width: `${val / total * 100}%`, background: c.color }} /></div>
            <b>{money(val, currency)}</b>
          </div>
        )
      })}
    </div>
  )
}

function Field({ label, value, onChange }: { label: string; value: string; onChange: (s: string) => void }) {
  return <label className="form-label">{label}<input type="number" value={value} onChange={e => onChange(e.target.value)} /></label>
}

function Insight({ icon, title, text }: { icon: string; title: string; text: string }) {
  return <div className="panel insight"><div className="insight-icon">{icon}</div><div><h3>{title}</h3><p>{text}</p></div></div>
}

type ChatMessage = { role: 'user' | 'assistant'; content: string; agent?: string }

function AssistantPanel({ transactions }: { transactions: Transaction[] }) {
  const [messages, setMessages] = useState<ChatMessage[]>([
    {
      role: 'assistant',
      content: 'Привет! Я FinFlow AI. Могу разобрать расходы, составить бюджет, найти точки экономии и помочь со стратегией погашения долгов. Я опираюсь на операции в твоём аккаунте.'
    }
  ])

  const [prompt, setPrompt] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  async function send(text = prompt) {
    const question = text.trim()

    if (!question || busy || !supabase) return

    const next = [...messages, { role: 'user' as const, content: question }]

    setMessages(next)
    setPrompt('')
    setBusy(true)
    setError('')

    const { data, error: invokeError } = await supabase.functions.invoke('finance-assistant', {
      body: {
        message: question,
        history: messages.slice(-8).map(m => ({ role: m.role, content: m.content }))
      }
    })

    setBusy(false)

    if (invokeError || !data?.answer) {
      setError(invokeError?.message || data?.error || 'Не удалось получить ответ. Проверь настройку ИИ-функции в Supabase.')
      return
    }

    setMessages([...next, { role: 'assistant', content: data.answer, agent: data.agent }])
  }

  return (
    <section>
      <PageTitle title="FinFlow AI" sub="Три специализированных помощника, работающих с твоими финансовыми данными" />

      <div className="ai-hero">
        <div className="ai-orb"><Bot size={34} /></div>
        <div>
          <span className="eyebrow">FINFLOW INTELLIGENCE</span>
          <h2>Не просто чат — финансовая команда</h2>
          <p>Аналитик расходов, бюджетный коуч и стратег по долгам. Режим выбирается автоматически по твоему вопросу.</p>
        </div>
      </div>

      <div className="agent-grid">
        <div className="agent-card"><b>📊 Аналитик</b><span>Структура расходов, динамика и утечки денег</span></div>
        <div className="agent-card"><b>🎯 Бюджет-коуч</b><span>Лимиты, накопления и реалистичный план</span></div>
        <div className="agent-card"><b>🧮 Стратег по долгам</b><span>Лавина, снежный ком и досрочные платежи</span></div>
      </div>

      <div className="panel ai-chat">
        <div className="panel-head">
          <div><h3>Личный финансовый диалог</h3><p>Контекст: {transactions.length} операций в твоём аккаунте</p></div>
          <span className="pill">AI online*</span>
        </div>

        <div className="chat-log">
          {messages.map((m, i) => (
            <div className={`chat-line ${m.role}`} key={i}>
              <div className="chat-bubble">{m.agent && <small>{m.agent}</small>}{m.content}</div>
            </div>
          ))}
          {busy && <div className="chat-line assistant"><div className="chat-bubble typing">Анализирую данные…</div></div>}
        </div>

        <div className="chat-suggestions">
          <button onClick={() => send('Разбери мои расходы и найди три главные точки экономии')}>Где я теряю деньги?</button>
          <button onClick={() => send('Составь реалистичный месячный бюджет по моим операциям')}>Составь бюджет</button>
          <button onClick={() => send('Какую стратегию погашения долгов выбрать?')}>План погашения долгов</button>
        </div>

        <form className="chat-compose" onSubmit={e => { e.preventDefault(); send() }}>
          <input value={prompt} onChange={e => setPrompt(e.target.value)} placeholder="Спроси о своих финансах…" maxLength={1200} />
          <button className="primary" disabled={busy || !prompt.trim()}>Отправить</button>
        </form>

        {error && <p className="chat-error">{error}</p>}

        <p className="ai-disclaimer">
          * Для работы нужен серверный ключ модели в Supabase. ИИ может ошибаться; ответы информационные и не являются индивидуальной инвестиционной рекомендацией.
        </p>
      </div>
    </section>
  )
}
