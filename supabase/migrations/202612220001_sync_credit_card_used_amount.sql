-- Keep credit_cards.credit_used_amount synchronized with purchases and payments.
-- Existing manually-entered usage is treated as opening unpaid usage.
begin;
update public.credit_cards cc
set credit_used_amount = greatest(
  0,
  cc.credit_used_amount
  + coalesce((select sum(ts.amount) from public.transaction_splits ts
      where ts.credit_card_id=cc.id and ts.payment_method='credit_card'),0)
  - coalesce((select sum(cp.amount) from public.card_payments cp
      where cp.credit_card_id=cc.id),0)
);

create or replace function public.record_credit_card_purchase(
 p_credit_card_id uuid,p_occurred_on date,p_name text,p_total_amount numeric,p_note text default null
) returns uuid language plpgsql security invoker set search_path='' as $$
declare v_user_id uuid:=auth.uid(); v_transaction_id uuid;
begin
 if v_user_id is null then raise exception '請先登入。'; end if;
 if p_total_amount is null or p_total_amount<=0 then raise exception '金額必須大於 0。'; end if;
 if p_name is null or length(trim(p_name))=0 then raise exception '請輸入消費項目。'; end if;
 perform 1 from public.credit_cards where id=p_credit_card_id and user_id=v_user_id and is_active=true for update;
 if not found then raise exception '找不到這張有效的信用卡。'; end if;
 insert into public.transactions(user_id,kind,occurred_on,name,total_amount,currency_code,note)
 values(v_user_id,'expense',p_occurred_on,trim(p_name),p_total_amount,'TWD',nullif(trim(coalesce(p_note,'')),''))
 returning id into v_transaction_id;
 insert into public.transaction_splits(user_id,transaction_id,payment_method,amount,credit_card_id)
 values(v_user_id,v_transaction_id,'credit_card',p_total_amount,p_credit_card_id);
 update public.credit_cards set credit_used_amount=credit_used_amount+p_total_amount
 where id=p_credit_card_id and user_id=v_user_id;
 return v_transaction_id;
end; $$;

create or replace function public.record_credit_card_payment(
 p_credit_card_id uuid,p_wallet_account_id uuid,p_paid_on date,p_amount numeric,p_note text default null
) returns uuid language plpgsql security invoker set search_path='' as $$
declare v_user_id uuid:=auth.uid(); v_balance numeric(18,2); v_currency text;
 v_payment_id uuid; v_used numeric(14,2);
begin
 if v_user_id is null then raise exception '請先登入。'; end if;
 if p_amount is null or p_amount<=0 then raise exception '繳款金額必須大於 0。'; end if;
 select credit_used_amount into v_used from public.credit_cards
 where id=p_credit_card_id and user_id=v_user_id and is_active=true for update;
 if not found then raise exception '找不到這張有效的信用卡。'; end if;
 if p_amount>v_used then raise exception '繳款金額不可超過目前未繳／已使用額度。'; end if;
 select balance,currency_code into v_balance,v_currency from public.wallet_accounts
 where id=p_wallet_account_id and user_id=v_user_id and is_active=true for update;
 if not found then raise exception '找不到選擇的銀行／現金帳戶。'; end if;
 if v_currency<>'TWD' then raise exception '目前信用卡繳款僅支援 TWD 帳戶。'; end if;
 if v_balance<p_amount then raise exception '銀行／現金帳戶餘額不足。'; end if;
 update public.wallet_accounts set balance=balance-p_amount where id=p_wallet_account_id and user_id=v_user_id;
 insert into public.card_payments(user_id,credit_card_id,paid_on,amount,note)
 values(v_user_id,p_credit_card_id,p_paid_on,p_amount,nullif(trim(coalesce(p_note,'')),''))
 returning id into v_payment_id;
 update public.credit_cards set credit_used_amount=greatest(0,credit_used_amount-p_amount)
 where id=p_credit_card_id and user_id=v_user_id;
 return v_payment_id;
end; $$;
grant execute on function public.record_credit_card_purchase(uuid,date,text,numeric,text) to authenticated;
grant execute on function public.record_credit_card_payment(uuid,uuid,date,numeric,text) to authenticated;
commit;
