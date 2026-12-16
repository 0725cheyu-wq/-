alter table public.credit_cards
  add column if not exists credit_limit numeric(14,2) not null default 0,
  add column if not exists credit_used_amount numeric(14,2) not null default 0;

alter table public.credit_cards
  add constraint credit_cards_credit_limit_nonnegative
    check (credit_limit >= 0),
  add constraint credit_cards_credit_used_nonnegative
    check (credit_used_amount >= 0);

comment on column public.credit_cards.credit_limit is 'Manually maintained credit limit; independent of transactions and payments.';
comment on column public.credit_cards.credit_used_amount is 'Manually maintained used credit amount; independent of transactions and payments.';
