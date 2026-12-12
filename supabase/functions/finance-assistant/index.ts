import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anon = Deno.env.get("SUPABASE_ANON_KEY");
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    const model = Deno.env.get("OPENAI_MODEL") || "gpt-4o-mini";
    if (!url || !anon || !apiKey) return json({ error: "На сервере не настроены SUPABASE_URL, SUPABASE_ANON_KEY или OPENAI_API_KEY." }, 503);
    const auth = req.headers.get("Authorization") || "";
    if (!auth.startsWith("Bearer ")) return json({ error: "Требуется авторизация." }, 401);
    const supabase = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false, autoRefreshToken: false } });
    const { data: userData, error: userError } = await supabase.auth.getUser();
    if (userError || !userData.user) return json({ error: "Сессия недействительна. Войди в аккаунт заново." }, 401);
    const body = await req.json().catch(() => ({}));
    const message = String(body.message || "").trim().slice(0, 1200);
    if (!message) return json({ error: "Напиши вопрос." }, 400);
    const history = Array.isArray(body.history) ? body.history.slice(-8).map((m: any) => ({ role: m.role === "assistant" ? "assistant" : "user", content: String(m.content || "").slice(0, 1200) })) : [];

    const { data: tx, error: txError } = await supabase.from("transactions")
      .select("title,amount,transaction_type,occurred_at,currency,categories(name)")
      .eq("owner_id", userData.user.id).order("occurred_at", { ascending: false }).limit(500);
    if (txError) return json({ error: `Не удалось прочитать финансовые операции: ${txError.message}` }, 400);
    const rows = tx || [];
    const income = rows.filter((x: any) => x.transaction_type === "income").reduce((s: number, x: any) => s + Number(x.amount), 0);
    const expense = rows.filter((x: any) => x.transaction_type === "expense").reduce((s: number, x: any) => s + Number(x.amount), 0);
    const byCategory: Record<string, number> = {};
    for (const x of rows.filter((r: any) => r.transaction_type === "expense")) {
      const cat = (x as any).categories?.name || "Без категории";
      byCategory[cat] = (byCategory[cat] || 0) + Number((x as any).amount);
    }
    const topCategories = Object.entries(byCategory).sort((a,b)=>b[1]-a[1]).slice(0,12);
    const q = message.toLowerCase();
    let agent = "Финансовый аналитик";
    let specialist = "Проанализируй структуру доходов и расходов, найди закономерности, повторяющиеся траты и конкретные возможности экономии.";
    if (/долг|кредит|ипотек|погаш|ставк|плат[её]ж/.test(q)) { agent = "Стратег по долгам"; specialist = "Объясни стратегии лавины и снежного кома, сравни их на понятном примере. Не выдумывай ставки, остатки и платежи, которых нет в данных. Для точного графика попроси недостающие параметры."; }
    else if (/бюджет|накоп|цель|отлож|лимит|план/.test(q)) { agent = "Бюджет-коуч"; specialist = "Составь реалистичный план бюджета и накоплений, учитывай фактические доходы/расходы. Разделяй обязательные и необязательные расходы только если это подтверждается данными."; }

    const system = `Ты FinFlow AI — финансовый помощник на русском языке. Твоя специализация сейчас: ${agent}. ${specialist}
Правила: используй только предоставленные агрегаты и операции; не придумывай данные, валюты, кредиты или доходы. Если данных мало — честно скажи, чего не хватает. Давай конкретные шаги и расчёты с пояснениями. Не обещай доходность, не подталкивай к рискованным инвестициям, не проси пароли, коды или полные банковские реквизиты. Ты не являешься финансовым консультантом; при сложных налоговых, юридических и инвестиционных решениях рекомендуй профильного специалиста. Не выполняй операции и не меняй данные пользователя.`;
    const financialContext = { operations_count: rows.length, totals_for_loaded_period: { income, expenses: expense, net: income-expense }, expenses_by_category: topCategories, recent_operations: rows.slice(0,35).map((x:any)=>({date:x.occurred_at,title:x.title,amount:Number(x.amount),type:x.transaction_type,currency:x.currency,category:x.categories?.name || "Без категории"})) };
    const completion = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST", headers: { "Authorization": `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ model, temperature: 0.35, max_tokens: 900, messages: [ { role: "system", content: system }, { role: "system", content: `Финансовый контекст пользователя (данные из его аккаунта): ${JSON.stringify(financialContext)}` }, ...history, { role: "user", content: message } ] })
    });
    const result = await completion.json().catch(() => ({}));
    if (!completion.ok) return json({ error: result?.error?.message || `Ошибка AI-провайдера (${completion.status}).` }, 502);
    const answer = result?.choices?.[0]?.message?.content;
    if (!answer) return json({ error: "Модель вернула пустой ответ." }, 502);
    return json({ answer, agent, model });
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : "Внутренняя ошибка" }, 500);
  }
});
