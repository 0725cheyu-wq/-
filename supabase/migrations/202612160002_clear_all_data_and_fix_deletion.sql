-- Allow deleting income even when its funds have already been spent.
-- Wallet balances are constrained to be non-negative, so clamp the corrected
-- balance at zero instead of aborting the deletion.

create or replace function public.delete_current_month_transactions(
  p_delete_income boolean default false,
  p_delete_expense boolean default false
)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_month_start date := date_trunc('month', timezone('Asia/Taipei', now()))::date;
  v_month_end date;
  v_transaction_ids uuid[] := array[]::uuid[];
  v_tx record;
  v_impact record;
  v_count integer := 0;
begin
  if v_user_id is null then raise exception '請先登入後再操作。'; end if;
  if not coalesce(p_delete_income, false) and not coalesce(p_delete_expense, false) then
    raise exception '請至少選擇收入紀錄或支出紀錄。';
  end if;
  v_month_end := (v_month_start + interval '1 month')::date;

  for v_tx in
    select t.id from public.transactions t
    where t.user_id = v_user_id
      and t.occurred_on >= v_month_start and t.occurred_on < v_month_end
      and ((coalesce(p_delete_income,false) and t.kind='income')
        or (coalesce(p_delete_expense,false) and t.kind='expense'))
    order by t.id for update
  loop
    v_transaction_ids := array_append(v_transaction_ids, v_tx.id);
  end loop;

  v_count := coalesce(array_length(v_transaction_ids,1),0);
  if v_count = 0 then return 0; end if;

  for v_impact in
    select t.wallet_account_id,
      sum(case when t.kind='expense' then t.total_amount else -t.total_amount end) as balance_delta
    from public.transactions t
    where t.user_id=v_user_id and t.id=any(v_transaction_ids)
      and t.wallet_account_id is not null
    group by t.wallet_account_id order by t.wallet_account_id
  loop
    perform 1 from public.wallet_accounts wa
    where wa.id=v_impact.wallet_account_id and wa.user_id=v_user_id for update;
    if not found then raise exception '找不到收支紀錄所屬的錢包帳戶；資料未刪除。'; end if;
    update public.wallet_accounts
      set balance = greatest(0, balance + v_impact.balance_delta)
    where id=v_impact.wallet_account_id and user_id=v_user_id;
  end loop;

  delete from public.transaction_splits s
    where s.user_id=v_user_id and s.transaction_id=any(v_transaction_ids);
  delete from public.transactions t
    where t.user_id=v_user_id and t.id=any(v_transaction_ids);
  return v_count;
end;
$$;

create or replace function public.delete_wallet_transaction(p_transaction_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_tx public.transactions%rowtype;
begin
  if v_user_id is null then raise exception '請先登入。'; end if;
  select * into v_tx from public.transactions
    where id=p_transaction_id and user_id=v_user_id for update;
  if not found then raise exception '找不到這筆收支紀錄。'; end if;

  if v_tx.wallet_account_id is not null then
    perform 1 from public.wallet_accounts
      where id=v_tx.wallet_account_id and user_id=v_user_id for update;
    if not found then raise exception '找不到這筆紀錄所屬的錢包帳戶。'; end if;
    update public.wallet_accounts
      set balance = greatest(0, balance + case when v_tx.kind='expense'
        then v_tx.total_amount else -v_tx.total_amount end)
      where id=v_tx.wallet_account_id and user_id=v_user_id;
  end if;

  delete from public.transaction_splits
    where transaction_id=p_transaction_id and user_id=v_user_id;
  delete from public.transactions where id=p_transaction_id and user_id=v_user_id;
end;
$$;

create or replace function public.clear_all_user_data()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_total integer := 0;
  v_rows integer := 0;
begin
  if v_user_id is null then raise exception '請先登入後再操作。'; end if;

  delete from public.snapshot_audit_events where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.monthly_snapshots where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.transaction_splits where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.transactions where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.card_payments where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.investment_trades where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.investment_dividends where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.monthly_budgets where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.asset_value_history where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.insurance_policies where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.investments where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.credit_cards where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.wallet_accounts where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  delete from public.categories where user_id=v_user_id;
  get diagnostics v_rows = row_count; v_total := v_total + v_rows;

  return v_total;
end;
$$;

revoke all on function public.clear_all_user_data() from public;
revoke all on function public.clear_all_user_data() from anon;
grant execute on function public.clear_all_user_data() to authenticated;
