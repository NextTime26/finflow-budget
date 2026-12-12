export const lang = localStorage.getItem('lang') || 'ru'
export const setLang = (l: string) => { localStorage.setItem('lang', l); location.reload() }
const en: Record<string, string> = { 'Главная': 'Home', 'Операции': 'Activity', 'Аналитика': 'Stats', 'Кредиты': 'Loans', 'Цели': 'Goals', 'Советы': 'Tips', 'Ещё': 'More', 'Настройки': 'Settings', 'Язык': 'Language', 'Валюта': 'Currency', 'Счета': 'Accounts', 'Новый счёт': 'New account', 'Сменить тему': 'Toggle theme', 'Выйти': 'Sign out', 'Войти или зарегистрироваться': 'Sign in or sign up', 'Поддержка': 'Support', 'Тарифы со скидкой 50%': 'Plans at 50% off', 'Без аккаунта: данные на этом устройстве': 'Guest: data stays on this device' }
export const tr = (s: string) => (lang === 'en' && en[s]) || s
