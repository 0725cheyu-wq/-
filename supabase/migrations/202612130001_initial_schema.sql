-- PersonalFinanceApp initial schema
-- Apply in Supabase SQL Editor. All user-owned tables use RLS.
-- This migration is designed for Supabase Auth (auth.uid()).

begin;

create extension if not exists pgcrypto;

-- User profile, created automatically when a Supabase Auth user signs up.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  currency_code text not null default 'TWD',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'name', new.raw_user_meta_data ->> 'full_name'))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- User-defined income/expense categories.
create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  kind text not null check (kind in ('income', 'expense')),
  icon text,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  unique (user_id, name, kind)
);

-- A transaction is counted once. Payment methods/card allocations live in splits.
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('income', 'expense')),
  occurred_on date not null,
  name text not null,
  category_id uuid references public.categories(id) on delete set null,
  total_amount numeric(18,2) not null check (total_amount > 0),
  currency_code text not null default 'TWD',
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.credit_cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  bank_name text not null,
  card_name text not null,
  last_four text check (last_four is null or last_four ~ '^[0-9]{4}$'),
  closing_day smallint check (closing_day between 1 and 31),
  due_day smallint check (due_day between 1 and 31),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.transaction_splits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  transaction_id uuid not null references public.transactions(id) on delete cascade,
  payment_method text not null check (payment_method in (
    'cash', 'credit_card', 'line_pay', '全支付', '台灣Pay',
    'other_e_payment', 'bank_transfer', 'other'
  )),
  amount numeric(18,2) not null check (amount > 0),
  credit_card_id uuid references public.credit_cards(id) on delete restrict,
  foreign_currency_code text,
  foreign_amount numeric(18,2),
  foreign_fee numeric(18,2) not null default 0 check (foreign_fee >= 0),
  created_at timestamptz not null default now(),
  check (
    (payment_method = 'credit_card' and credit_card_id is not null)
    or (payment_method <> 'credit_card' and credit_card_id is null)
  )
);

create table if not exists public.card_payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  credit_card_id uuid not null references public.credit_cards(id) on delete restrict,
  paid_on date not null,
  amount numeric(18,2) not null check (amount > 0),
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.investments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  asset_type text not null check (asset_type in ('tw_stock', 'us_stock', 'hk_stock', 'etf', 'crypto', 'fund', 'other')),
  symbol text,
  name text not null,
  currency_code text not null default 'TWD',
  manual_price numeric(18,6) check (manual_price is null or manual_price >= 0),
  latest_price numeric(18,6) check (latest_price is null or latest_price >= 0),
  quote_updated_at timestamptz,
  is_archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.investment_trades (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  investment_id uuid not null references public.investments(id) on delete restrict,
  trade_type text not null check (trade_type in ('buy', 'sell')),
  traded_on date not null,
  quantity numeric(24,8) not null check (quantity > 0),
  unit_price numeric(24,8) not null check (unit_price >= 0),
  fees numeric(18,2) not null default 0 check (fees >= 0),
  tax numeric(18,2) not null default 0 check (tax >= 0),
  total_amount numeric(18,2) not null check (total_amount > 0),
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.investment_dividends (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  investment_id uuid not null references public.investments(id) on delete restrict,
  received_on date not null,
  amount numeric(18,2) not null check (amount > 0),
  currency_code text not null default 'TWD',
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.monthly_budgets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category_id uuid not null references public.categories(id) on delete cascade,
  year_month date not null,
  amount numeric(18,2) not null check (amount > 0),
  created_at timestamptz not null default now(),
  unique (user_id, category_id, year_month)
);

-- Immutable-at-close monthly summaries; later edits are recorded separately.
create table if not exists public.monthly_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  year_month date not null,
  snapshot_data jsonb not null,
  closed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (user_id, year_month)
);

create table if not exists public.snapshot_audit_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  snapshot_id uuid not null references public.monthly_snapshots(id) on delete cascade,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- Updated timestamps.
drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at before update on public.profiles
for each row execute procedure public.set_updated_at();
drop trigger if exists transactions_set_updated_at on public.transactions;
create trigger transactions_set_updated_at before update on public.transactions
for each row execute procedure public.set_updated_at();
drop trigger if exists cards_set_updated_at on public.credit_cards;
create trigger cards_set_updated_at before update on public.credit_cards
for each row execute procedure public.set_updated_at();
drop trigger if exists investments_set_updated_at on public.investments;
create trigger investments_set_updated_at before update on public.investments
for each row execute procedure public.set_updated_at();

-- Enable RLS and grant each authenticated user access only to their own rows.
do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'profiles', 'categories', 'transactions', 'credit_cards',
    'transaction_splits', 'card_payments', 'investments',
    'investment_trades', 'investment_dividends', 'monthly_budgets',
    'monthly_snapshots', 'snapshot_audit_events'
  ]
  loop
    execute format('alter table public.%I enable row level security', table_name);
    execute format('drop policy if exists %I on public.%I', table_name || '_select_own', table_name);
    execute format('drop policy if exists %I on public.%I', table_name || '_insert_own', table_name);
    execute format('drop policy if exists %I on public.%I', table_name || '_update_own', table_name);
    execute format('drop policy if exists %I on public.%I', table_name || '_delete_own', table_name);
    execute format(
      'create policy %I on public.%I for select to authenticated using (user_id = (select auth.uid()))',
      table_name || '_select_own', table_name
    );
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (user_id = (select auth.uid()))',
      table_name || '_insert_own', table_name
    );
    execute format(
      'create policy %I on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))',
      table_name || '_update_own', table_name
    );
    execute format(
      'create policy %I on public.%I for delete to authenticated using (user_id = (select auth.uid()))',
      table_name || '_delete_own', table_name
    );
  end loop;
end $$;

-- profiles uses id rather than user_id, so replace its policies explicitly.
drop policy if exists profiles_select_own on public.profiles;
drop policy if exists profiles_insert_own on public.profiles;
drop policy if exists profiles_update_own on public.profiles;
drop policy if exists profiles_delete_own on public.profiles;
create policy profiles_select_own on public.profiles
for select to authenticated using (id = (select auth.uid()));
create policy profiles_insert_own on public.profiles
for insert to authenticated with check (id = (select auth.uid()));
create policy profiles_update_own on public.profiles
for update to authenticated using (id = (select auth.uid()))
with check (id = (select auth.uid()));
create policy profiles_delete_own on public.profiles
for delete to authenticated using (id = (select auth.uid()));

-- Prevent API roles from bypassing RLS; only authenticated users need table access.
grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.profiles, public.categories, public.transactions, public.credit_cards,
  public.transaction_splits, public.card_payments, public.investments,
  public.investment_trades, public.investment_dividends, public.monthly_budgets,
  public.monthly_snapshots, public.snapshot_audit_events
to authenticated;

commit;
