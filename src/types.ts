export type TxType = 'income' | 'expense'
export type Transaction = {
  id: string; title: string; category: string; amount: number;
  type: TxType; date: string; account: string; note?: string
}
export type Category = { id: string; name: string; icon: string; color: string; type: TxType }
export type Debt = { id: string; name: string; balance: number; rate: number; payment: number; dueDay: number }
