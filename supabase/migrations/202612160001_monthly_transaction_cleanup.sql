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
  v_balance numeric(18,2);
  v_count integer := 0;
begin
  if v_user_id is null then
    raise exception '請先登入後再操作。';
  end if;

  if not coalesce(p_delete_income, false) and not coalesce(p_delete_expense, false) then
    raise exception '請至少選擇收入紀錄或支出紀錄。';
  end if;

  v_month_end := (v_month_start + interval '1 month')::date;

  for v_tx in
    select t.id
    from public.transactions as t
    where t.user_id = v_user_id
      and t.occurred_on >= v_month_start
      and t.occurred_on < v_month_end
      and (
        (coalesce(p_delete_income, false) and t.kind = 'income')
        or (coalesce(p_delete_expense, false) and t.kind = 'expense')
      )
    order by t.id
    for update
  loop
    v_transaction_ids := array_append(v_transaction_ids, v_tx.id);
  end loop;

  v_count := coalesce(array_length(v_transaction_ids, 1), 0);
  if v_count = 0 then
    return 0;
  end if;

  for v_impact in
    select
      t.wallet_account_id,
      sum(case when t.kind = 'expense' then t.total_amount else -t.total_amount end) as balance_delta
    from public.transactions as t
    where t.user_id = v_user_id
      and t.id = any(v_transaction_ids)
      and t.wallet_account_id is not null
    group by t.wallet_account_id
    order by t.wallet_account_id
  loop
    select wa.balance
      into v_balance
    from public.wallet_accounts as wa
    where wa.id = v_impact.wallet_account_id
      and wa.user_id = v_user_id
    for update;

    if not found then
      raise exception '找不到收支紀錄所屬的錢包帳戶；資料未刪除。';
    end if;

    if v_balance + v_impact.balance_delta < 0 then
      raise exception '帳戶目前餘額不足以沖回所選收入，為避免帳目錯誤，本次沒有刪除任何資料。';
    end if;

    update public.wallet_accounts
      set balance = balance + v_impact.balance_delta
    where id = v_impact.wallet_account_id
      and user_id = v_user_id;
  end loop;

  delete from public.transaction_splits as s
  where s.user_id = v_user_id
    and s.transaction_id = any(v_transaction_ids);

  delete from public.transactions as t
  where t.user_id = v_user_id
    and t.id = any(v_transaction_ids);

  return v_count;
end;
$$;

revoke all on function public.delete_current_month_transactions(boolean, boolean) from public;
revoke all on function public.delete_current_month_transactions(boolean, boolean) from anon;
grant execute on function public.delete_current_month_transactions(boolean, boolean) to authenticated;
