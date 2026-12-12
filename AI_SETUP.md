# FinFlow AI deployment

The frontend calls `supabase.functions.invoke('finance-assistant')`.

Required server secret:

- `OPENAI_API_KEY` — your API key from the model provider.
- `OPENAI_MODEL` — optional, defaults to `gpt-4o-mini`.

Deploy:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase secrets set OPENAI_API_KEY=YOUR_KEY OPENAI_MODEL=gpt-4o-mini
supabase functions deploy finance-assistant
```

The Edge Function validates the caller via Supabase Auth, queries only that user's transactions through RLS, and routes the prompt to one of three specialist instruction profiles. It never writes to the database. Do not expose provider keys in client-side environment variables.
