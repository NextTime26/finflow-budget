export const money = (value: number, currency = 'RUB') =>
  new Intl.NumberFormat('ru-RU', { style: 'currency', currency, maximumFractionDigits: 0 }).format(value)

export function annuityPayment(principal: number, annualRate: number, months: number) {
  if (months <= 0 || principal <= 0) return 0
  const r = annualRate / 100 / 12
  if (r === 0) return principal / months
  return principal * r / (1 - Math.pow(1 + r, -months))
}

export function differentiatedPayment(principal: number, annualRate: number, months: number, month: number) {
  if (months <= 0 || principal <= 0) return 0
  const base = principal / months
  const remaining = principal - base * (month - 1)
  return base + remaining * (annualRate / 100 / 12)
}

export function savingsProjection(monthly: number, annualRate: number, months: number, start = 0) {
  const r = annualRate / 100 / 12
  let total = start
  for (let i = 0; i < months; i++) total = total * (1 + r) + monthly
  return total
}

export function debtSnowball(debts: { name: string; balance: number; rate: number; payment: number }[]) {
  return [...debts].sort((a, b) => a.balance - b.balance)
}
export function debtAvalanche(debts: { name: string; balance: number; rate: number; payment: number }[]) {
  return [...debts].sort((a, b) => b.rate - a.rate)
}