# Product architecture

## Product vision
A mobile-first personal and household finance workspace: track cash flow, plan budgets and goals, understand debt, and get explainable AI guidance.

## Main domains
- Identity: profiles, households, memberships, invitations.
- Money: accounts, transactions, categories, recurring rules.
- Planning: budgets, financial goals.
- Liabilities: debts and payment schedule.
- Intelligence: aggregated insights, scenario calculations, AI conversations.
- Preferences: locale, currency, theme, category appearance.

## Security principles
- Never put service-role keys or AI provider secrets in the client.
- Every household resource is scoped through membership.
- Use RLS on every user-data table.
- Validate amounts, currency codes, ownership and role permissions on the server.
- Log security-sensitive membership and invitation events.

## Delivery phases
1. Prototype UI and pure calculation functions.
2. Auth + database + user-owned records.
3. Household invitations and role-aware RLS.
4. Budgets, goals, recurring transactions, export/import.
5. Debt schedule and scenario comparison.
6. AI insights with consent, rate limits and server-side provider calls.
7. QA, accessibility, backups, observability and production deployment.
