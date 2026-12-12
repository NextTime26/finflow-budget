import type { Category, Debt, Transaction } from '../types'

export const categories: Category[] = [
  { id: 'food', name: 'Продукты', icon: '🛒', color: '#F4A261', type: 'expense' },
  { id: 'transport', name: 'Транспорт', icon: '🚕', color: '#6C8EF5', type: 'expense' },
  { id: 'home', name: 'Дом', icon: '🏠', color: '#A78BFA', type: 'expense' },
  { id: 'fun', name: 'Развлечения', icon: '🎮', color: '#F472B6', type: 'expense' },
  { id: 'health', name: 'Здоровье', icon: '💊', color: '#34D399', type: 'expense' },
  { id: 'salary', name: 'Зарплата', icon: '💼', color: '#34D399', type: 'income' },
  { id: 'cafe', name: 'Кафе', icon: '☕', color: '#D9A066', type: 'expense' },
  { id: 'subs', name: 'Подписки', icon: '🔁', color: '#38BDF8', type: 'expense' },
  { id: 'side', name: 'Подработка', icon: '🧰', color: '#4ADE80', type: 'income' },
  { id: 'other', name: 'Другое', icon: '✨', color: '#94A3B8', type: 'expense' }
]
export const initialTransactions: Transaction[] = [
  { id: '1', title: 'Зарплата', category: 'Зарплата', amount: 95000, type: 'income', date: '2026-12-05', account: 'Основная карта' },
  { id: '2', title: 'Пятёрочка', category: 'Продукты', amount: 2480, type: 'expense', date: '2026-12-08', account: 'Основная карта' },
  { id: '3', title: 'Такси', category: 'Транспорт', amount: 640, type: 'expense', date: '2026-12-08', account: 'Основная карта' },
  { id: '4', title: 'Подписки', category: 'Развлечения', amount: 899, type: 'expense', date: '2026-12-07', account: 'Виртуальная карта' },
  { id: '5', title: 'Кофейня', category: 'Развлечения', amount: 520, type: 'expense', date: '2026-12-06', account: 'Основная карта' },
  { id: '6', title: 'Фриланс', category: 'Другое', amount: 12000, type: 'income', date: '2026-12-03', account: 'Основная карта' }
]
export const debts: Debt[] = [
  { id: 'd1', name: 'Кредитная карта', balance: 68000, rate: 29.9, payment: 4500, dueDay: 15 },
  { id: 'd2', name: 'Потребительский кредит', balance: 214000, rate: 17.5, payment: 9200, dueDay: 22 }
]