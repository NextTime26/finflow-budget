# FinFlow — мобильный финансовый PWA

FinFlow — mobile-first приложение для личных финансов. Стек: React + TypeScript + Vite, Supabase Auth/Postgres/RLS, Supabase Edge Functions, OpenAI-compatible AI endpoint.

## Что реализовано в этом комплекте

- Регистрация, вход и выход через Supabase Auth.
- Личные финансовые операции: доходы и расходы сохраняются в Supabase и загружаются после входа.
- Основной счёт создаётся автоматически при первом входе.
- Пользовательские категории создаются при добавлении операции.
- Список долгов/кредитов сохраняется в Supabase; добавление обязательств и аннуитетный калькулятор.
- Стратегии погашения «лавина» и «снежный ком».
- Аналитика операций за последние 7 дней и разбивка расходов по категориям.
- PWA manifest и service worker.
- FinFlow AI: серверный AI endpoint с тремя специализированными режимами — аналитик, бюджет-коуч, стратег по долгам. Режим выбирается по смыслу вопроса. Контекст берётся из операций авторизованного пользователя; ключ модели не попадает в браузер.
- SQL-схема с RLS-политиками для личных записей.

## 1. Переменные Vercel

В проекте Vercel должны быть заданы:

- `VITE_SUPABASE_URL` = URL твоего проекта Supabase.
- `VITE_SUPABASE_ANON_KEY` = публичный publishable/anon key Supabase.

После изменения переменных запусти Redeploy.

## 2. База Supabase

Для нового проекта выполни `supabase/migrations/001_initial_schema.sql` в SQL Editor Supabase.

Если таблицы уже созданы из предыдущей версии FinFlow — не запускай исходную миграцию повторно без необходимости. Схема должна содержать таблицы `profiles`, `accounts`, `categories`, `transactions`, `debts` и RLS-политики из миграции.

## 3. Настройка настоящего ИИ

ИИ работает через Supabase Edge Function `finance-assistant`. Секреты хранятся только на сервере Supabase, не в Vercel frontend env.

Установи Supabase CLI, выполни вход и привяжи проект:

```bash
npm install -g supabase
supabase login
supabase link --project-ref YOUR_PROJECT_REF
```

Задай серверные секреты:

```bash
supabase secrets set OPENAI_API_KEY=YOUR_OPENAI_API_KEY OPENAI_MODEL=gpt-4o-mini
```

Опубликуй функцию:

```bash
supabase functions deploy finance-assistant
```

`SUPABASE_URL` и `SUPABASE_ANON_KEY` доступны Edge Functions как стандартные переменные Supabase. Функция проверяет пользовательскую сессию и читает операции с RLS от имени текущего пользователя. Service role key не используется.

## 4. Загрузка на GitHub и Vercel

1. Распакуй архив.
2. Загрузи содержимое папки проекта в корень репозитория `CooLERRR2018/finflow-budget`, заменив старые файлы.
3. Vercel должен быть подключён к этому репозиторию и ветке `main`.
4. Настройки сборки Vite: `npm run build`, Output Directory `dist`, Install Command `npm install`.
5. После push дождись статуса Ready.
6. Открой сайт, зарегистрируй аккаунт и добавь тестовую операцию. Перезагрузи страницу — операция должна остаться.
7. После публикации Edge Function открой ИИ-помощника и задай вопрос о своих расходах.

## Локальный запуск

```bash
npm install
cp .env.example .env.local
# заполни VITE_SUPABASE_URL и VITE_SUPABASE_ANON_KEY
npm run dev
```

## Важные границы этой версии

Это полноценная рабочая основа PWA, но не банковское приложение и не нативный iOS/Android релиз. Семейные приглашения/роли, автоматический импорт банков, платежи, валютная конвертация по курсу, цели накоплений, регулярные платежи, push-уведомления и публикация в App Store/Google Play требуют отдельных этапов и интеграций. AI endpoint даёт рекомендации по данным операций, но не совершает финансовые действия. Не помещай OpenAI API key или Supabase service role key в frontend или Vercel `VITE_` переменные.
