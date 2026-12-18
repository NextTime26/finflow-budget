# FinFlow v2 — личные и семейные финансы

Мобильное PWA-приложение с локальным гостевым режимом, входом по email и OAuth, счетами, операциями, аналитикой, целями, кредитами, сценариями экономии, настройками языка/валюты, семейным пространством и тарифной витриной.

## Что реализовано

- Гостевой режим без регистрации; локальное хранение и PWA-установка.
- Бесплатный лимит до 3 счетов; серверная проверка лимита для аккаунтов.
- Email-регистрация/вход и OAuth через Google и Apple (после настройки провайдеров в Supabase).
- Счета, доходы/расходы, категории с иконками и цветами, бюджет, аналитика, цели, долги и кредитный калькулятор.
- Сценарии экономии с конкретными шагами, фильтрами и планами действий.
- Русский/английский интерфейс, выбор валюты и темы.
- Семейный доступ: 2 участника бесплатно, 4/7/12 в платных планах; приглашения по ссылке, роли и серверная проверка доступа к выбранным счетам.
- Тарифная витрина, раздел поддержки Telegram/VK и экспорт/импорт резервной копии.
- ИИ-помощник удалён полностью. Реклама пока не включена.

## Запуск локально

```bash
npm install
cp .env.example .env
npm run dev
```

Без Supabase приложение открывается в гостевом режиме: данные сохраняются локально в браузере. Для регистрации, синхронизации и семейных приглашений нужны настройки Supabase.

## Публикация на Vercel

- Framework preset: **Vite**
- Build command: `npm run build`
- Output directory: `dist`
- Install command: `npm install`
- Root directory: корень проекта

Добавь в Vercel Environment Variables:

- `VITE_SUPABASE_URL` — URL проекта Supabase.
- `VITE_SUPABASE_ANON_KEY` — публичный publishable/anon key.
- `VITE_SUPPORT_TELEGRAM_URL` — реальная ссылка на поддержку в Telegram.
- `VITE_SUPPORT_VK_URL` — реальная ссылка на поддержку ВКонтакте.

После добавления переменных сделай Redeploy. В `.env.example` уже указаны URL и публичный publishable key Supabase из текущего проекта; в Vercel оставь существующие значения переменных без изменений.

## Supabase

В текущем приложении личные данные хранятся в `user_vault`, семейные данные — в `finflow_household_vault`; доступ к семейным данным выдаётся через защищённые RPC-функции с проверкой ролей и account IDs.

1. Открой Supabase → SQL Editor.
2. Выполни целиком `supabase/migrations/002_finflow_v2.sql`. Миграция создаёт отдельные таблицы с префиксом `finflow_` и не переписывает прежние `households`, `household_members`, `accounts`, `transactions` и другие таблицы.
3. В Authentication → Providers включи Email.
4. При необходимости включи Google и Apple и укажи их OAuth credentials.
5. В Authentication → URL Configuration добавь домен Vercel в Site URL и Redirect URLs.

OAuth-кнопки Google и Apple в приложении используют Supabase OAuth. Они заработают после включения соответствующих провайдеров и настройки callback URLs в самих провайдерах.

### Семейные приглашения

Создатель создаёт семейную группу, выбирает email, роль и разрешения, после чего приложение вызывает SQL RPC и копирует приглашение-ссылку. Приглашённый участник должен открыть ссылку, войти под тем же email и принять приглашение. Для почтовой доставки приглашений отдельная Edge Function не обязательна: можно отправить скопированную ссылку вручную.

Права хранятся на сервере. Семейные данные выдаются через RPC с фильтрацией по разрешённым account IDs. Участник с правом только добавления не может менять/удалять существующие операции; изменение проверяется сервером. Роль с `manage=true` получает полный доступ к семейным счетам.

## Тарифы

Тарифная витрина уже содержит согласованные цены со скидкой 50%:

- Семья — 499 ₽/мес. (обычная цена 998 ₽), до 4 участников.
- Семья Плюс — 699 ₽/мес. (обычная цена 1 398 ₽), до 7 участников.
- Семья Мега — 999 ₽/мес. (обычная цена 1 998 ₽), до 12 участников.
- Убрать рекламу — 99 ₽/мес. (обычная цена 198 ₽).
- Убрать рекламу навсегда — 999 ₽ (обычная цена 1 998 ₽).

**Важно:** платёжный провайдер и webhook пока не подключены. Кнопки тарифов не списывают деньги и не активируют подписку. После выбора провайдера нужно добавить серверную проверку платежей, которая будет менять `finflow_subscriptions` через service-role ключ на сервере. Никогда не помещай service-role key в `VITE_` переменные или браузерный код.

## Ограничения текущей сборки

- Реальные списания по подпискам не включены: нужен выбранный платёжный провайдер и серверный webhook.
- Рекламная сеть не подключена; частотные ограничения будут добавлены после выбора сети.
- Telegram/VK support URLs — переменные конфигурации, замени их на свои реальные ссылки.
- Google/Apple OAuth заработает после включения провайдеров и настройки callback URLs в Supabase.

## Валюты и язык

Интерфейс поддерживает русский и английский языки; доступны RUB, USD, EUR, GBP, KZT, TRY, AED и CNY. Переключение валюты меняет формат и обозначение сумм, но **не выполняет конвертацию по курсу**. Для мультивалютных счетов и актуальных FX-курсов потребуется отдельный этап.

## Реклама

Рекламные блоки намеренно не включены до выбора рекламной сети и правил частоты. Витрина платных тарифов и поля статуса подписки подготовлены.

## Поддержка

В `.env` или Vercel Environment Variables замени `your_support` на реальные Telegram- и VK-ссылки проекта.

## Установка на телефон

Открой опубликованный адрес в Safari на iPhone → Поделиться → На экран «Домой» → Добавить. На Android открой сайт в Chrome → меню → Установить приложение / Добавить на главный экран.

## Сборка и проверка

`npm run build` создаёт production bundle в `dist`. В этой среде сетевой доступ к npm registry недоступен, поэтому зависимости не удалось установить и production build не был выполнен здесь. Синтаксис JavaScript проверен Node.js (`node --check`). Vercel выполнит установку зависимостей и сборку при деплое.


## Обновление v3
- Удалён раздел «Советы».
- Удалён калькулятор кредита.
- Добавлены отдельные кнопки быстрого добавления дохода и расхода.
- Добавлено скрытие сумм кнопкой-глазом на главном экране.
- Добавлен расчёт стратегии погашения долгов: «Лавина» и «Снежный ком».
- Текст тарифного блока: «Больше возможностей — Семейный доступ и операции без ограничений».


## Обновление семейного доступа (v3)

После обновления кода один раз выполни в Supabase SQL Editor файл `supabase/migrations/003_family_links_permissions.sql` (после миграции `002_finflow_v2.sql`). Он включает приглашения по одноразовой ссылке без email-отправки, подпись участника, роли участник/создатель и отдельные права на цели, долги и категории. Ссылка действует 7 дней и принимается один раз. Для QR-кода используется библиотека QRCode.js с CDN; если CDN недоступен, ссылка всё равно доступна для копирования.

Новые семейные тарифы в интерфейсе: до 5 участников — 990 ₽/мес (обычная цена 1 980 ₽), до 10 — 1 790 ₽/мес (обычная цена 3 580 ₽). Реклама в семейных тарифах остаётся. Платёжный провайдер по-прежнему не подключён.


## FinFlow Family update (v6)

This build adds a family spending dashboard with monthly income/expense totals, per-member attribution for new transactions, member spending breakdowns, and a recent family expense feed. New transactions store the authenticated member ID so family totals can be attributed to the correct person. Older transactions without that metadata remain included in family totals and are labelled as having an unknown author.

The income/expense tabs in the transaction form now use a dedicated capture-phase click handler and update the hidden transaction type and category list together. Invite creation selects all currently available accounts by default. When editing a member's rights, at least one account must be selected if viewing is enabled.

### Required Supabase migration

After the existing `003_family_links_permissions.sql` migration has been applied, run `supabase/migrations/004_family_permissions_integrity.sql` in the Supabase SQL Editor. This replaces the family-state save RPC with checks for separate add, edit, and delete permissions, prevents direct account balance edits, and merges only accounts assigned to the member.

The JavaScript syntax was checked with `node --check`. A full Vite production build was not run in this environment because dependency installation did not complete.


## FinFlow Family update (v7)

This branch adds:
- Detailed member profiles with monthly income/expense totals, category breakdowns, and recent transaction history, limited to the transactions visible to the signed-in member.
- Family chores with assignees, descriptions, reward amounts, and an explicit review step.
- Rewards are not counted as money when a task is merely created or marked complete. Only the family owner (or an authorized reviewer in a future extension) can approve a completed task. Approval creates one income transaction in the selected family account and updates that account balance in the same database transaction.
- Members with the `manage_tasks` permission can create tasks.
- A touch-first pointer handler and stronger hit-area styling for the income/expense tabs.

### Required Supabase migration for v7

Run `supabase/migrations/005_family_tasks_rewards.sql` in the Supabase SQL Editor **after** migrations 003 and 004. It creates the task table and secured RPC functions for listing, creating, completing, returning, and approving tasks. The approval RPC prevents duplicate reward credits and writes the reward transaction into the shared household vault.

A GitHub Actions workflow now runs `node --check src/main.js` and `npm run build` for this branch and its pull request. Do not merge the branch until the workflow passes and the new Supabase migration has been applied.

## FinFlow v9 — transaction composer and family privacy

- Transaction categories are presented as icon tiles instead of a dropdown.
- Members can create a category from the transaction form with a custom label, one of 40 icons, and a colour.
- Family members have separate category libraries; one member's category edits do not overwrite another member's choices.
- The transaction composer uses a fixed, safe-area-aware mobile layout and a refreshed floating add button.
- Modal click delegation is fixed so actions inside overlays (including recording a transaction for a selected family member) are handled.
- Transaction writes wait for the household RPC and restore the previous local state if the financial save fails.
- The PWA service-worker cache is versioned as finflow-shell-v9 so deployed clients do not keep serving the previous app shell.

### Database migrations

For a fresh deployment, apply migrations in order after the base FinFlow schema:
1. 003_family_links_permissions.sql
2. 004_family_permissions_integrity.sql
3. 005_family_tasks_rewards.sql
4. 006_family_member_privacy_and_permissions.sql
5. 007_member_category_libraries.sql

Migrations 005–007 are applied to the connected FinFlow Supabase project. Migration 007 creates finflow_member_categories with RLS and per-user row ownership.

### Release status and external dependencies

The v9 preview build and GitHub build workflow pass. The core family privacy smoke tests (owner delegated entry, private member read/write, and cross-member category isolation) were run inside rollback-only database transactions.

This repository is not yet a fully monetized launch:
- The payment provider and payment webhook are not connected. The displayed tariff buttons do not charge or activate subscriptions.
- The AI assistant is currently absent from the app.
- Advertising is not connected.
- Replace the support Telegram/VK placeholders with the real FinFlow support destinations before public launch.
- Currency selection changes formatting only; it does not convert balances or transactions at live FX rates.
- Enable Supabase leaked-password protection before accepting public registrations.
