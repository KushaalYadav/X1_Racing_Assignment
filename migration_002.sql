-- ============================================================================
-- COMMUNITY LIBRARY — MIGRATION 002: RESERVATIONS
-- A member can reserve a book whose copies are all out on loan, and is
-- notified (status flips to 'notified') when a copy comes back.
-- Run after migration.sql.
-- ============================================================================

-- 1. TABLE
create table reservations (
  id          uuid primary key default gen_random_uuid(),
  member_id   uuid not null references members(id) on delete cascade,
  book_id     uuid not null references books(id)   on delete cascade,
  status      text not null default 'waiting'
              check (status in ('waiting','notified','fulfilled','cancelled')),
  reserved_at timestamptz not null default now(),
  notified_at timestamptz,
  closed_at   timestamptz
);

-- 2. ONE OPEN RESERVATION PER MEMBER PER BOOK
create unique index uq_reservations_one_open
  on reservations (member_id, book_id)
  where status in ('waiting','notified');

-- 3. INDEXES
create index idx_reservations_member on reservations (member_id);
create index idx_reservations_queue  on reservations (book_id, reserved_at)
  where status = 'waiting';

-- 4. RULE: ONLY RESERVE A BOOK THAT HAS NO FREE COPY
-- security definer because members cannot read other people's loans (RLS),
-- but this check must count all of them.
create or replace function enforce_book_unavailable()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total int;
  v_out   int;
begin
  select copies_total into v_total from books where id = new.book_id;
  select count(*) into v_out
    from loans where book_id = new.book_id and returned_on is null;

  if v_out < v_total then
    raise exception 'This book has a free copy. Borrow it instead of reserving.';
  end if;
  return new;
end;
$$;

create trigger trg_reservation_requires_unavailable
  before insert on reservations
  for each row execute function enforce_book_unavailable();

-- 5. NOTIFY THE NEXT PERSON IN LINE WHEN A LOAN IS RETURNED
create or replace function notify_next_reservation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.returned_on is null and new.returned_on is not null then
    update reservations
       set status = 'notified', notified_at = now()
     where id = (
       select id from reservations
        where book_id = new.book_id and status = 'waiting'
        order by reserved_at
        limit 1
        for update skip locked
     );
  end if;
  return new;
end;
$$;

create trigger trg_loan_returned
  after update of returned_on on loans
  for each row execute function notify_next_reservation();

-- 6. ROW LEVEL SECURITY (same private model as members and loans)
alter table reservations enable row level security;

create policy reservations_select_own on reservations
  for select using (auth.uid() = member_id);

create policy reservations_insert_own on reservations
  for insert with check (auth.uid() = member_id and status = 'waiting');

create policy reservations_cancel_own on reservations
  for update
  using (auth.uid() = member_id)
  with check (auth.uid() = member_id and status = 'cancelled');
-- No delete policy: reservation history is kept.


-- 7. VERIFICATION
do $$
declare
  v_ok boolean;
  v_asha uuid; v_ravi uuid; v_guide uuid; v_em uuid;
  v_loan uuid; v_res uuid;
begin
  select count(*) = 1 into v_ok from information_schema.tables
   where table_schema='public' and table_name='reservations';
  raise notice '[1/6] reservations table created .......... %', case when v_ok then 'PASS' else 'FAIL' end;

  select relrowsecurity into v_ok from pg_class where oid = 'public.reservations'::regclass;
  raise notice '[2/6] row level security enabled .......... %', case when v_ok then 'PASS' else 'FAIL' end;

  select count(*) >= 3 into v_ok from pg_policies
   where schemaname='public' and tablename='reservations';
  raise notice '[3/6] policies exist ...................... %', case when v_ok then 'PASS' else 'FAIL' end;

  select id into v_asha  from members where email='asha@example.com';
  select id into v_ravi  from members where email='ravi@example.com';
  select id into v_guide from books where title='The Guide';
  select id into v_em    from books where title='Em and the Big Hoom';

  -- 4: cannot reserve a book that has a free copy
  begin
    insert into reservations (member_id, book_id) values (v_ravi, v_guide);
    v_ok := false;
  exception when raise_exception then v_ok := true;
  end;
  raise notice '[4/6] cannot reserve an available book .... %', case when v_ok then 'PASS' else 'FAIL' end;

  -- put the only copy of Em on loan, then reserve it
  insert into loans (member_id, book_id) values (v_asha, v_em) returning id into v_loan;
  insert into reservations (member_id, book_id) values (v_ravi, v_em) returning id into v_res;

  -- 5: same member cannot reserve the same book twice while open
  begin
    insert into reservations (member_id, book_id) values (v_ravi, v_em);
    v_ok := false;
  exception when unique_violation then v_ok := true;
  end;
  raise notice '[5/6] duplicate open reservation blocked .. %', case when v_ok then 'PASS' else 'FAIL' end;

  -- 6: returning the book notifies the reserver
  update loans set returned_on = current_date where id = v_loan;
  select (status = 'notified' and notified_at is not null) into v_ok
    from reservations where id = v_res;
  raise notice '[6/6] return notifies the reserver ........ %', case when v_ok then 'PASS' else 'FAIL' end;

  -- clean up test rows so seed data stays as it was
  delete from reservations where id = v_res;
  delete from loans where id = v_loan;
end$$;
