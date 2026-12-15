-- Wallet balances and linked investment trades.
-- Apply once in Supabase SQL Editor. Existing transactions and investments are preserved.

begin;

create table if not exists public.wallet_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  balance numeric(18,2) not null default 0 check (balance >= 0),
  currency_code text not null default 'TWD',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.investments
  add column if not exists quantity numeric(24,8) not null default 0
    check (quantity >= 0),
  add column if not exists cost_basis numeric(18,2) not null default 0
    check (cost_basis >= 0);

alter table public.investment_trades
  add column if not exists wallet_account_id uuid
    references public.wallet_accounts(id) on delete restrict;

drop trigger if exists wallet_accounts_set_updated_at on public.wallet_accounts;
create trigger wallet_accounts_set_updated_at before update on public.wallet_accounts
for each row execute procedure public.set_updated_at();

alter table public.wallet_accounts enable row level security;
drop policy if exists wallet_accounts_select_own on public.wallet_accounts;
drop policy if exists wallet_accounts_insert_own on public.wallet_accounts;
drop policy if exists wallet_accounts_update_own on public.wallet_accounts;
drop policy if exists wallet_accounts_delete_own on public.wallet_accounts;

create policy wallet_accounts_select_own on public.wallet_accounts
for select to authenticated using (user_id = (select auth.uid()));
create policy wallet_accounts_insert_own on public.wallet_accounts
for insert to authenticated with check (user_id = (select auth.uid()));
create policy wallet_accounts_update_own on public.wallet_accounts
for update to authenticated using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));
create policy wallet_accounts_delete_own on public.wallet_accounts
for delete to authenticated using (user_id = (select auth.uid()));

grant select, insert, update, delete on public.wallet_accounts to authenticated;

-- A single database transaction keeps the wallet and holding in sync.
create or replace function public.record_investment_trade(
  p_investment_id uuid,
  p_wallet_account_id uuid,
  p_trade_type text,
  p_traded_on date,
  p_quantity numeric,
  p_unit_price numeric,
  p_fees numeric default 0,
  p_tax numeric default 0,
  p_note text default null
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_balance numeric(18,2);
  v_currency text;
  v_investment_currency text;
  v_old_quantity numeric(24,8);
  v_old_cost numeric(18,2);
  v_gross numeric(18,2);
  v_total numeric(18,2);
  v_trade_id uuid;
begin
  if v_user_id is null then
    raise exception '請先登入。';
  end if;
  if p_trade_type not in ('buy', 'sell') then
    raise exception '交易類型不正確。';
  end if;
  if p_quantity <= 0 or p_unit_price < 0 or coalesce(p_fees,0) < 0 or coalesce(p_tax,0) < 0 then
    raise exception '股數、價格或費用不正確。';
  end if;

  select quantity, cost_basis, currency_code
    into v_old_quantity, v_old_cost, v_investment_currency
  from public.investments
  where id = p_investment_id and user_id = v_user_id and is_archived = false
  for update;
  if not found then raise exception '找不到這筆持股。'; end if;

  select balance, currency_code into v_balance, v_currency
  from public.wallet_accounts
  where id = p_wallet_account_id and user_id = v_user_id and is_active = true
  for update;
  if not found then raise exception '找不到選擇的銀行帳戶。'; end if;
  if v_currency <> v_investment_currency then
    raise exception '銀行帳戶與股票幣別不同，請先選擇相同幣別的帳戶。';
  end if;

  v_gross := round(p_quantity * p_unit_price, 2);
  if p_trade_type = 'buy' then
    v_total := v_gross + coalesce(p_fees,0) + coalesce(p_tax,0);
    if v_balance < v_total then raise exception '銀行餘額不足。'; end if;
    update public.wallet_accounts set balance = balance - v_total
      where id = p_wallet_account_id and user_id = v_user_id;
    update public.investments
      set quantity = quantity + p_quantity,
          cost_basis = cost_basis + v_total
      where id = p_investment_id and user_id = v_user_id;
  else
    if v_old_quantity < p_quantity then raise exception '賣出股數不可超過目前持有股數。'; end if;
    v_total := v_gross - coalesce(p_fees,0) - coalesce(p_tax,0);
    if v_total <= 0 then raise exception '扣除手續費與稅額後，入帳金額必須大於 0。'; end if;
    update public.wallet_accounts set balance = balance + v_total
      where id = p_wallet_account_id and user_id = v_user_id;
    update public.investments
      set quantity = quantity - p_quantity,
          cost_basis = case
            when quantity = p_quantity then 0
            else greatest(0, cost_basis - round(cost_basis * p_quantity / quantity, 2))
          end
      where id = p_investment_id and user_id = v_user_id;
  end if;

  insert into public.investment_trades (
    user_id, investment_id, wallet_account_id, trade_type, traded_on,
    quantity, unit_price, fees, tax, total_amount, note
  ) values (
    v_user_id, p_investment_id, p_wallet_account_id, p_trade_type, p_traded_on,
    p_quantity, p_unit_price, coalesce(p_fees,0), coalesce(p_tax,0), v_total, p_note
  ) returning id into v_trade_id;

  return v_trade_id;
end;
$$;

grant execute on function public.record_investment_trade(
  uuid, uuid, text, date, numeric, numeric, numeric, numeric, text
) to authenticated;

commit;
