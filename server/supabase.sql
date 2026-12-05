-- ============================================================
-- SAIL:41 (지휘역량강화센터 일정·업무 보드) - Supabase 설정 (v6.30: 카카오 카드 단추 문구(41플랫폼에서 직접 보기 · 이미지 바로 보기) · v6.29: 카카오 테스트는 자동 글이 없으면 그날 수동 게시 글로 · v6.28: 카카오 브리핑 이미지 카드(41망에서 직접 확인 · 이미지로 보기) · v6.27: 카카오톡 '나와의 채팅' 자동 공유(ictc_kakao_*, 06:58 갱신·07:04 발송) · v6.26: 0mile 연동(메모 맞추기 ictc_zm · 사용량 · 오래된 첨부 정리) · v6.25: 브리핑 글쓴이 이름 SAIL AI · v6.24: 아침 브리핑 푸시 알림(ictc_push·ictc_kv·GitHub Actions 깨우기) · v6.23: 브리핑에서 취소 일정은 건수 제외·[취소] 표시 · v6.22: 첨부 형식 확대(동영상·소리·zip 변형)·조각 업로드 · v6.21: 뉴스 순위 소방 정책 +80 최우선, 인천 +50, 소방 무관 기사 −50 · v6.20: 브리핑 공유 이미지 경로 · v6.19: 해외 −15 · v6.18: 지역 −8·무피해 −3·해프닝 −10·칼럼 −6 · v6.17: 해프닝 기사 감점 · v6.16: 인천 사건·시 정책만 최우선, 사망 가점 · v6.15: 뉴스 창 24시간·지역/전국 가중 · v6.14: 뉴스 5개·인천 최우선 · v6.13: 뉴스 수집을 DB 안에서(pg_net) · v6.12: 브리핑에 소방 뉴스 3개 · 내일·업무 절 삭제 · v6.11: 브리핑 평일 07:00 · v6.10: 관리자 브리핑 테스트는 매번 새 글 · v6.9: 브리핑 내일 일정은 건수만 · v6.8: 브리핑 목록에서 기한 지난 업무 제외 · v6.7: 브리핑 지금 올리기(관리자) · v6.6: 평일 08:00 아침 브리핑(pg_cron) · v6.5: 일정·업무 사진 첨부 경로 items/ 허용 · v6.4: 입력 크기 제한 · 일정↔연동카드 삭제·복구 일관성 · 41망 삭제 글 휴지통 · v6.3: 첨부 100MB · v6: 부서별 톡방 + 입장코드)
-- Supabase 대시보드 → SQL Editor → New query 에 전체를 붙여넣고 Run.
-- 여러 번 실행해도 안전합니다. 기존 데이터와 이미 설정한 PIN은 유지됩니다.
--
-- ★ 처음 설치할 때만 아래 두 PIN을 바꾸세요 (이미 설치된 경우 무시됨):
--    edit_pin : 편집 PIN (대시보드 관리, 사용자 관리, JSON 가져오기 등 관리 작업)
--    view_pin : 조회 PIN (링크를 여는 직원이 입력). 조회와 일정·주요업무 추가·수정·삭제 가능. '' 로 두면 누구나.
-- ============================================================
-- Supabase 는 pgcrypto 를 extensions 스키마에 두므로 모든 함수의 search_path 에 extensions 를 포함한다.
-- (로컬 PostgreSQL 처럼 extensions 스키마가 없으면 무시된다)
create extension if not exists pgcrypto;

-- 공용 항목 (일정·주요업무) + 개인업무
create table if not exists public.ictc_items (
  id          text primary key,
  kind        text not null,
  data        jsonb not null,
  updated_at  timestamptz not null default now()
);
alter table public.ictc_items add column if not exists board text not null default 'main';
alter table public.ictc_items drop constraint if exists ictc_items_kind_check;
alter table public.ictc_items add constraint ictc_items_kind_check check (kind in ('schedule', 'tasks', 'personal', 'chat'));
drop index if exists public.ictc_items_kind_board_idx;
create index if not exists ictc_items_kind_board_updated_idx on public.ictc_items (kind, board, updated_at desc);


-- 삭제 항목 보관(휴지통). 조회 PIN 으로 누구나 삭제할 수 있으므로 지운 항목의 사본을 30일 보관한다.
-- 삭제·JSON 가져오기(replace)·대시보드 삭제·개인업무 삭제 때 자동으로 쌓이고, 삭제가 일어날 때마다 30일 지난 행을 정리한다(cron 불필요).
-- 복구: select * from ictc_deleted_list('편집PIN');  →  select ictc_restore('편집PIN', seq);
create table if not exists public.ictc_items_deleted (
  seq         bigserial primary key,
  id          text not null,
  kind        text not null,
  board       text not null,
  data        jsonb not null,
  updated_at  timestamptz not null,
  deleted_at  timestamptz not null default now(),
  reason      text not null default 'delete'
);
create index if not exists ictc_items_deleted_deleted_at_idx on public.ictc_items_deleted (deleted_at);
create index if not exists ictc_items_deleted_id_idx on public.ictc_items_deleted (id);   -- 복구 때 연동 짝(일정 ↔ sch- 카드) 찾기

-- 대시보드 목록
create table if not exists public.ictc_boards (
  id          text primary key,
  name        text not null,
  created_at  timestamptz not null default now()
);
insert into public.ictc_boards (id, name) values ('main', '지휘역량강화센터') on conflict (id) do nothing;

-- 개인업무 사용자 (행정전화번호 뒤 4자리 = id, 이름 = 확인값)
create table if not exists public.ictc_users (
  id          text primary key,
  name        text not null,
  pin_hash    text not null,
  created_at  timestamptz not null default now()
);

create table if not exists public.ictc_settings (
  key   text primary key,
  value text not null
);
insert into public.ictc_settings (key, value) values ('edit_pin', '1234'), ('view_pin', '0000')
on conflict (key) do nothing;

-- 테이블 직접 접근 차단 (정책 없음 → 함수로만 접근)
alter table public.ictc_items    enable row level security;
alter table public.ictc_settings enable row level security;
alter table public.ictc_boards   enable row level security;
alter table public.ictc_users    enable row level security;
alter table public.ictc_items_deleted enable row level security;
drop policy if exists "ictc public read" on public.ictc_items;

-- 이전 버전 함수 정리 (시그니처 변경)
drop function if exists public.ictc_list(text, text);
drop function if exists public.ictc_save(text, text, jsonb);
drop function if exists public.ictc_delete(text, text, text);
drop function if exists public.ictc_replace(text, text, jsonb);

-- ---------- PIN 검증 ----------
create or replace function public.ictc_check_pin(p_pin text)
returns boolean language sql security definer set search_path = public, extensions as $$
  select exists (select 1 from public.ictc_settings where key = 'edit_pin' and value = coalesce(p_pin, ''));
$$;
create or replace function public.ictc_check_view_pin(p_pin text)
returns boolean language sql security definer set search_path = public, extensions as $$
  select coalesce((select value from public.ictc_settings where key = 'view_pin'), '') = ''
      or exists (select 1 from public.ictc_settings where key in ('view_pin', 'edit_pin') and value = coalesce(p_pin, ''));
$$;
-- PIN 틀릴 때마다 0.8초 지연 (무차별 대입 완화). 함수 안의 raise 는 트랜잭션을 롤백하므로
-- 실패 횟수를 테이블에 남기는 방식은 Supabase(자율 트랜잭션 없음)에서 동작하지 않는다. 지연은 롤백과 무관하게 적용된다.
create or replace function public.ictc_fail_delay()
returns void language sql security definer set search_path = public, extensions as $$ select pg_sleep(0.8); $$;

create or replace function public.ictc_require_view(p_pin text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if coalesce(p_pin, '') = '' and coalesce((select value from public.ictc_settings where key = 'view_pin'), '') <> '' then
    raise exception 'VIEW_PIN_REQUIRED';
  end if;
  if not public.ictc_check_view_pin(p_pin) then
    perform public.ictc_fail_delay();
    raise exception 'VIEW_PIN_INVALID';
  end if;
end $$;
create or replace function public.ictc_require_edit(p_pin text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.ictc_check_pin(p_pin) then
    perform public.ictc_fail_delay();
    raise exception 'PIN_INVALID';
  end if;
end $$;

-- ---------- 항목 검사 (내부 전용) ----------
-- 화면은 제목 100자·메모 500자·상세 1000자·톡방 글 600자·첨부 10개로 제한하지만 서버도 한 행 64KB·id 100자를 넘기지 않게 막는다.
create or replace function public.ictc_check_item(p_item jsonb)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_item is null or jsonb_typeof(p_item) <> 'object' or coalesce(p_item->>'id', '') = '' then raise exception 'ID_REQUIRED'; end if;
  if length(p_item->>'id') > 100 or pg_column_size(p_item) > 65536 then raise exception 'ITEM_TOO_LARGE'; end if;
end $$;

-- ---------- 삭제 전 사본 보관 (내부 전용) ----------
-- p_id 가 null 이면 kind·board 전체. 30일 지난 보관 행은 이때 함께 정리한다.
create or replace function public.ictc_trash(p_kind text, p_board text, p_id text, p_reason text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  insert into public.ictc_items_deleted (id, kind, board, data, updated_at, reason)
  select i.id, i.kind, i.board, i.data, i.updated_at, coalesce(p_reason, 'delete') from public.ictc_items i
   where i.kind = p_kind and i.board = p_board and (p_id is null or i.id = p_id);
  delete from public.ictc_items_deleted where deleted_at < now() - interval '30 days';
end $$;

-- ---------- 공용 항목 ----------
create or replace function public.ictc_list(p_pin text, p_kind text, p_board text default 'main')
returns table (data jsonb, updated_at timestamptz) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  if p_kind not in ('schedule', 'tasks') then raise exception 'KIND_INVALID'; end if;   -- chat 은 ictc_chat_* (입장코드) 로만
  return query select i.data, i.updated_at from public.ictc_items i
    where i.kind = p_kind and i.board = coalesce(p_board, 'main') order by i.updated_at desc;
end $$;

-- 일정·주요업무의 추가·수정·삭제는 조회 PIN 을 아는 직원 누구나 가능 (편집 PIN 은 관리 작업 전용)
create or replace function public.ictc_save(p_pin text, p_kind text, p_item jsonb, p_board text default 'main')
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  if p_kind not in ('schedule', 'tasks') then raise exception 'KIND_INVALID'; end if;
  perform public.ictc_check_item(p_item);
  if not exists (select 1 from public.ictc_boards where id = coalesce(p_board, 'main')) then raise exception 'BOARD_NOT_FOUND'; end if;   -- 지워진 대시보드에 보이지 않는 행이 쌓이지 않게
  insert into public.ictc_items (id, kind, board, data, updated_at)
  values (p_item->>'id', p_kind, coalesce(p_board, 'main'), p_item, now())
  on conflict (id) do update set data = excluded.data, kind = excluded.kind, board = excluded.board, updated_at = now()
  where public.ictc_items.kind in ('schedule', 'tasks');   -- 같은 id 의 개인업무·톡방 행은 덮어쓰지 않음
end $$;

create or replace function public.ictc_delete(p_pin text, p_kind text, p_id text, p_board text default 'main')
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  if p_kind not in ('schedule', 'tasks') then raise exception 'KIND_INVALID'; end if;
  if coalesce(p_id, '') = '' then raise exception 'ID_REQUIRED'; end if;   -- id 없이 부르면 ictc_trash 가 전체를 복사하므로 막는다
  perform public.ictc_trash(p_kind, coalesce(p_board, 'main'), p_id, 'delete');
  delete from public.ictc_items where id = p_id and kind = p_kind and board = coalesce(p_board, 'main');
  -- 일정의 연동 주요업무 카드(id 'sch-'||일정id)는 같은 트랜잭션에서 함께 지운다 (화면이 따로 지우던 것을 서버가 보장)
  if p_kind = 'schedule' then
    perform public.ictc_trash('tasks', coalesce(p_board, 'main'), 'sch-' || p_id, 'delete');
    delete from public.ictc_items where id = 'sch-' || p_id and kind = 'tasks' and board = coalesce(p_board, 'main');
  end if;
end $$;

create or replace function public.ictc_replace(p_pin text, p_kind text, p_items jsonb, p_board text default 'main')
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_pin);
  if p_kind not in ('schedule', 'tasks') then raise exception 'KIND_INVALID'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then raise exception 'ITEMS_REQUIRED'; end if;
  if jsonb_array_length(p_items) > 10000 then raise exception 'ITEM_TOO_LARGE'; end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where jsonb_typeof(x) <> 'object') then raise exception 'ITEMS_REQUIRED'; end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where length(coalesce(x->>'id', '')) > 100 or pg_column_size(x) > 65536) then raise exception 'ITEM_TOO_LARGE'; end if;
  if not exists (select 1 from public.ictc_boards where id = coalesce(p_board, 'main')) then raise exception 'BOARD_NOT_FOUND'; end if;
  perform public.ictc_trash(p_kind, coalesce(p_board, 'main'), null, 'replace');
  delete from public.ictc_items where kind = p_kind and board = coalesce(p_board, 'main');
  -- 같은 id 가 여러 번 나오면 마지막 것만. 다른 종류·대시보드에 이미 있는 id 는 건너뛴다(덮어쓰지 않음)
  insert into public.ictc_items (id, kind, board, data, updated_at)
  select distinct on (t.id) t.id, p_kind, coalesce(p_board, 'main'), t.x, now()
  from (select coalesce(e.x->>'id', gen_random_uuid()::text) as id, e.x, e.ord from jsonb_array_elements(p_items) with ordinality as e(x, ord)) t
  order by t.id, t.ord desc
  on conflict (id) do nothing;
end $$;

-- ---------- 대시보드 ----------
create or replace function public.ictc_boards(p_pin text)
returns table (id text, name text) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  return query select b.id, b.name from public.ictc_boards b order by (b.id <> 'main'), b.created_at;
end $$;

create or replace function public.ictc_board_add(p_pin text, p_id text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_pin);
  if length(trim(coalesce(p_id, ''))) = 0 or length(p_id) > 64 then raise exception 'ID_REQUIRED'; end if;
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  if exists (select 1 from public.ictc_boards where id = p_id) then raise exception 'BOARD_EXISTS'; end if;
  insert into public.ictc_boards (id, name) values (p_id, left(trim(p_name), 60));
end $$;

create or replace function public.ictc_board_rename(p_pin text, p_id text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_pin);
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  update public.ictc_boards set name = left(trim(p_name), 60) where id = p_id;
  if not found then raise exception 'BOARD_NOT_FOUND'; end if;
end $$;

create or replace function public.ictc_board_delete(p_pin text, p_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_pin);
  if p_id = 'main' then raise exception 'BOARD_PROTECTED'; end if;
  perform public.ictc_trash('schedule', p_id, null, 'board_delete');
  perform public.ictc_trash('tasks', p_id, null, 'board_delete');
  delete from public.ictc_items where board = p_id and kind in ('schedule', 'tasks');
  delete from public.ictc_boards where id = p_id;
end $$;

-- ---------- 개인업무 ----------
create or replace function public.ictc_user_check(p_id text, p_pin text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select pin_hash into h from public.ictc_users where id = p_id;
  if h is null then raise exception 'USER_NOT_FOUND'; end if;
  if h <> crypt(coalesce(p_pin, ''), h) then
    perform public.ictc_fail_delay();
    raise exception 'USER_PIN_INVALID';
  end if;
end $$;

-- 등록: 팀 조회 PIN을 아는 사람(직원)만 가능
create or replace function public.ictc_user_register(p_view_pin text, p_id text, p_name text, p_pin text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_view_pin);
  if length(coalesce(p_id, '')) < 4 or length(p_id) > 20 then raise exception 'USER_ID_INVALID'; end if;
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'NAME_REQUIRED'; end if;
  if length(trim(coalesce(p_pin, ''))) < 4 then raise exception 'PIN_TOO_SHORT'; end if;   -- v4: 비밀번호 4자리
  if exists (select 1 from public.ictc_users where id = p_id) then raise exception 'USER_EXISTS'; end if;
  insert into public.ictc_users (id, name, pin_hash) values (p_id, left(trim(p_name), 20), crypt(p_pin, gen_salt('bf')));
  return left(trim(p_name), 20);
end $$;

create or replace function public.ictc_user_login(p_id text, p_pin text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  return (select name from public.ictc_users where id = p_id);
end $$;

create or replace function public.ictc_user_set_pin(p_id text, p_old text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_old);
  if length(trim(coalesce(p_new, ''))) < 4 then raise exception 'PIN_TOO_SHORT'; end if;
  -- v4: 비밀번호(4자리)와 이름은 별개. 이름은 ictc_user_rename 으로만 바꾼다
  update public.ictc_users set pin_hash = crypt(trim(p_new), gen_salt('bf')) where id = p_id;
end $$;

-- 개인업무 비밀번호 초기화(담당자, 편집 PIN). 본인이 잊었을 때 새 4자리를 정해 알려 주고 바꾸게 한다
create or replace function public.ictc_user_reset_pin(p_edit_pin text, p_id text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if length(trim(coalesce(p_new, ''))) < 4 then raise exception 'PIN_TOO_SHORT'; end if;
  update public.ictc_users set pin_hash = crypt(trim(p_new), gen_salt('bf')) where id = p_id;
  if not found then raise exception 'USER_NOT_FOUND'; end if;
end $$;

-- 개인업무 이름 변경(본인, 비밀번호 확인). 등록 때는 '직원 1234' 같은 기본 이름이 들어가고 본인이 바꾼다
create or replace function public.ictc_user_set_name(p_id text, p_pin text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'NAME_REQUIRED'; end if;
  update public.ictc_users set name = left(trim(p_name), 20) where id = p_id;
end $$;

-- 개인업무 이름 수정(담당자, 편집 PIN). 업무 카드의 담당자 표시도 이 이름을 쓴다
create or replace function public.ictc_user_rename(p_edit_pin text, p_id text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'NAME_REQUIRED'; end if;
  update public.ictc_users set name = left(trim(p_name), 20) where id = p_id;
  if not found then raise exception 'USER_NOT_FOUND'; end if;
end $$;

create or replace function public.ictc_personal_list(p_id text, p_pin text)
returns table (data jsonb, updated_at timestamptz) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  return query select i.data, i.updated_at from public.ictc_items i
    where i.kind = 'personal' and i.board = p_id order by i.updated_at desc;
end $$;

create or replace function public.ictc_personal_save(p_id text, p_pin text, p_item jsonb)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  perform public.ictc_check_item(p_item);
  insert into public.ictc_items (id, kind, board, data, updated_at)
  values (p_item->>'id', 'personal', p_id, p_item, now())
  on conflict (id) do update set data = excluded.data, updated_at = now()
  where public.ictc_items.kind = 'personal' and public.ictc_items.board = p_id;
end $$;

create or replace function public.ictc_personal_delete(p_id text, p_pin text, p_item_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  if coalesce(p_item_id, '') = '' then raise exception 'ID_REQUIRED'; end if;
  perform public.ictc_trash('personal', p_id, p_item_id, 'personal_delete');
  delete from public.ictc_items where id = p_item_id and kind = 'personal' and board = p_id;
end $$;

-- 개인업무 사용자 목록: select * from ictc_users_list('편집PIN');
create or replace function public.ictc_users_list(p_edit_pin text)
returns table (id text, name text, created_at timestamptz, item_count bigint) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  return query select u.id, u.name, u.created_at,
    (select count(*) from public.ictc_items i where i.kind = 'personal' and i.board = u.id)
    from public.ictc_users u order by u.created_at;
end $$;

-- 개인업무 사용자 삭제(개인업무 포함): select ictc_user_delete('편집PIN', '뒤4자리');
create or replace function public.ictc_user_delete(p_edit_pin text, p_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  perform public.ictc_trash('personal', p_id, null, 'user_delete');
  delete from public.ictc_items where kind = 'personal' and board = p_id;
  delete from public.ictc_users where id = p_id;
  if not found then raise exception 'USER_NOT_FOUND'; end if;
end $$;

-- ---------- 휴지통 (편집 PIN) ----------
-- 최근 삭제 항목 보기: select seq, kind, board, deleted_at, reason, data->>'title' from ictc_deleted_list('편집PIN');
--                    select * from ictc_deleted_list('편집PIN', 'schedule', 'main');   (종류·대시보드로 좁히기)
-- 복구:              select ictc_restore('편집PIN', 123);   (seq 값. 같은 id 가 다시 있으면 보관본으로 되돌림)
create or replace function public.ictc_deleted_list(p_edit_pin text, p_kind text default null, p_board text default null)
returns table (seq bigint, id text, kind text, board text, data jsonb, updated_at timestamptz, deleted_at timestamptz, reason text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  delete from public.ictc_items_deleted x where x.deleted_at < now() - interval '30 days';   -- 삭제가 한동안 없어도 목록을 열 때 정리 (출력 컬럼명과 겹치므로 별칭 필수)
  return query select d.seq, d.id, d.kind, d.board, d.data, d.updated_at, d.deleted_at, d.reason from public.ictc_items_deleted d
    where (p_kind is null or d.kind = p_kind) and (p_board is null or d.board = p_board)
    order by d.deleted_at desc, d.seq desc limit 500;
end $$;

-- 일정을 복구하면 함께 지워진 연동 주요업무 카드('sch-'||일정id)도, 연동 카드를 복구하면 그 일정도 보관본이 있으면 함께 되살린다.
create or replace function public.ictc_restore(p_edit_pin text, p_seq bigint)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare d record; pseq bigint;
begin
  perform public.ictc_require_edit(p_edit_pin);
  select * into d from public.ictc_items_deleted where seq = p_seq;
  if not found then raise exception 'DELETED_NOT_FOUND'; end if;
  if d.kind = 'personal' and not exists (select 1 from public.ictc_users where id = d.board) then raise exception 'USER_NOT_FOUND'; end if;
  if d.kind in ('schedule', 'tasks') and not exists (select 1 from public.ictc_boards where id = d.board) then raise exception 'BOARD_NOT_FOUND'; end if;
  if d.kind = 'chat' and not exists (select 1 from public.ictc_chat_rooms where id = d.board) then raise exception 'CHAT_ROOM_NOT_FOUND'; end if;
  insert into public.ictc_items (id, kind, board, data, updated_at)
  values (d.id, d.kind, d.board, d.data, now())
  on conflict (id) do update set data = excluded.data, board = excluded.board, updated_at = now()
  where public.ictc_items.kind = excluded.kind;   -- 같은 id 가 다른 종류로 있으면 건드리지 않음
  delete from public.ictc_items_deleted where seq = p_seq;
  if d.kind = 'schedule' then
    select x.seq into pseq from public.ictc_items_deleted x where x.kind = 'tasks' and x.board = d.board and x.id = 'sch-' || d.id order by x.deleted_at desc, x.seq desc limit 1;
  elsif d.kind = 'tasks' and d.id like 'sch-%' then
    select x.seq into pseq from public.ictc_items_deleted x where x.kind = 'schedule' and x.board = d.board and x.id = substr(d.id, 5) order by x.deleted_at desc, x.seq desc limit 1;
  end if;
  if pseq is not null and not exists (select 1 from public.ictc_items i join public.ictc_items_deleted x on x.id = i.id where x.seq = pseq) then
    insert into public.ictc_items (id, kind, board, data, updated_at)
    select x.id, x.kind, x.board, x.data, now() from public.ictc_items_deleted x where x.seq = pseq
    on conflict (id) do nothing;
    delete from public.ictc_items_deleted where seq = pseq;
  end if;
end $$;

-- ---------- 관리 ----------
-- 편집 PIN 변경: select ictc_set_pin('기존편집PIN', '새편집PIN');
-- 조회 PIN 변경: select ictc_set_view_pin('편집PIN', '새조회PIN');   ('' 이면 누구나 조회)
-- 개인업무 비밀번호 초기화: select ictc_user_reset_pin('편집PIN', '뒤4자리', '새비밀번호4자리');  이름 수정: select ictc_user_rename('편집PIN', '뒤4자리', '바른이름');
create or replace function public.ictc_set_pin(p_old text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_old);
  if length(coalesce(p_new, '')) < 4 then raise exception 'PIN_TOO_SHORT'; end if;
  update public.ictc_settings set value = p_new where key = 'edit_pin';
end $$;
create or replace function public.ictc_set_view_pin(p_edit_pin text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  insert into public.ictc_settings (key, value) values ('view_pin', coalesce(p_new, ''))
  on conflict (key) do update set value = excluded.value;
end $$;


-- ---------- 41망 톡방 (v6: 부서별 톡방 + 입장코드) ----------
-- 입장코드는 해시로만 저장. 기본 코드는 최초 설치 때만 들어가고(on conflict do nothing) 이후 ictc_chat_set_code 로 바꾼다.
create table if not exists public.ictc_chat_rooms (
  id          text primary key,
  name        text not null,
  code_hash   text not null,
  sort        int  not null default 0,
  created_at  timestamptz not null default now()
);
alter table public.ictc_chat_rooms enable row level security;
-- 함수 밖에서는 search_path 에 extensions 가 없어 gen_salt 를 못 찾으므로 DO 블록 안에서 경로를 지정한다
do $$
begin
  perform set_config('search_path', 'public, extensions', true);
  insert into public.ictc_chat_rooms (id, name, code_hash, sort) values
    ('ictc',        '지휘역량강화센터', crypt('5948', gen_salt('bf')), 1),
    ('edu-support', '교육지원과',       crypt('5914', gen_salt('bf')), 2),
    ('edu-plan',    '교육기획과',       crypt('5926', gen_salt('bf')), 3),
    ('training',    '훈련운영과',       crypt('5527', gen_salt('bf')), 4)
  on conflict (id) do nothing;
end $$;
-- v5 에서 'main' 톡방에 쓴 글은 지휘역량강화센터 톡방으로
update public.ictc_items set board = 'ictc' where kind = 'chat' and board = 'main';

create or replace function public.ictc_chat_check(p_room text, p_code text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select code_hash into h from public.ictc_chat_rooms where id = p_room;
  if h is null then raise exception 'CHAT_ROOM_NOT_FOUND'; end if;
  if h <> crypt(coalesce(p_code, ''), h) then
    perform public.ictc_fail_delay();
    raise exception 'CHAT_CODE_INVALID';
  end if;
end $$;

create or replace function public.ictc_chat_rooms(p_pin text)
returns table (id text, name text, sort int) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  return query select r.id, r.name, r.sort from public.ictc_chat_rooms r order by r.sort, r.created_at;
end $$;

-- 입장: 코드가 맞으면 톡방 이름을 돌려준다
create or replace function public.ictc_chat_join(p_pin text, p_room text, p_code text)
returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  perform public.ictc_chat_check(p_room, p_code);
  return (select name from public.ictc_chat_rooms where id = p_room);
end $$;

create or replace function public.ictc_chat_list(p_pin text, p_room text, p_code text)
returns table (data jsonb, updated_at timestamptz) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  perform public.ictc_chat_check(p_room, p_code);
  return query select i.data, i.updated_at from public.ictc_items i where i.kind = 'chat' and i.board = p_room order by i.updated_at desc;
end $$;

create or replace function public.ictc_chat_save(p_pin text, p_room text, p_code text, p_item jsonb)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  perform public.ictc_chat_check(p_room, p_code);
  perform public.ictc_check_item(p_item);
  -- 화면의 '글 삭제'는 {deleted:true} 자리표시로 덮어쓰는 방식이므로, 원문은 이때 휴지통(30일)에 남긴다
  if p_item->'deleted' = 'true'::jsonb then
    insert into public.ictc_items_deleted (id, kind, board, data, updated_at, reason)
    select i.id, i.kind, i.board, i.data, i.updated_at, 'delete' from public.ictc_items i
     where i.id = p_item->>'id' and i.kind = 'chat' and i.board = p_room and coalesce(i.data->'deleted', 'false'::jsonb) <> 'true'::jsonb;
  end if;
  insert into public.ictc_items (id, kind, board, data, updated_at)
  values (p_item->>'id', 'chat', p_room, p_item, now())
  on conflict (id) do update set data = excluded.data, updated_at = now()
  where public.ictc_items.kind = 'chat' and public.ictc_items.board = p_room;
  -- 톡방마다 최근 300개만 보관. 밀려난 옛 글은 휴지통 없이 지운다
  delete from public.ictc_items where kind = 'chat' and board = p_room and id not in (
    select id from public.ictc_items where kind = 'chat' and board = p_room order by updated_at desc limit 300);
end $$;

create or replace function public.ictc_chat_delete(p_pin text, p_room text, p_code text, p_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_view(p_pin);
  perform public.ictc_chat_check(p_room, p_code);
  if coalesce(p_id, '') = '' then raise exception 'ID_REQUIRED'; end if;
  perform public.ictc_trash('chat', p_room, p_id, 'delete');
  delete from public.ictc_items where id = p_id and kind = 'chat' and board = p_room;
end $$;

-- 관리(편집 PIN): 입장코드 변경, 이름 변경, 톡방 추가·삭제
create or replace function public.ictc_chat_set_code(p_edit_pin text, p_room text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if length(trim(coalesce(p_new, ''))) < 4 then raise exception 'CHAT_CODE_TOO_SHORT'; end if;
  update public.ictc_chat_rooms set code_hash = crypt(trim(p_new), gen_salt('bf')) where id = p_room;
  if not found then raise exception 'CHAT_ROOM_NOT_FOUND'; end if;
end $$;
create or replace function public.ictc_chat_room_rename(p_edit_pin text, p_room text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if length(trim(coalesce(p_name, ''))) < 1 then raise exception 'NAME_REQUIRED'; end if;
  update public.ictc_chat_rooms set name = left(trim(p_name), 60) where id = p_room;
  if not found then raise exception 'CHAT_ROOM_NOT_FOUND'; end if;
end $$;
create or replace function public.ictc_chat_room_add(p_edit_pin text, p_id text, p_name text, p_code text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if length(trim(coalesce(p_id, ''))) < 1 or length(trim(coalesce(p_name, ''))) < 1 then raise exception 'NAME_REQUIRED'; end if;
  if length(trim(p_id)) > 64 then raise exception 'ID_REQUIRED'; end if;
  if length(trim(coalesce(p_code, ''))) < 4 then raise exception 'CHAT_CODE_TOO_SHORT'; end if;
  if exists (select 1 from public.ictc_chat_rooms where id = trim(p_id)) then raise exception 'CHAT_ROOM_EXISTS'; end if;
  insert into public.ictc_chat_rooms (id, name, code_hash, sort)
  values (trim(p_id), left(trim(p_name), 60), crypt(trim(p_code), gen_salt('bf')), coalesce((select max(sort) from public.ictc_chat_rooms), 0) + 1);
end $$;
create or replace function public.ictc_chat_room_delete(p_edit_pin text, p_room text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  perform public.ictc_trash('chat', p_room, null, 'room_delete');
  delete from public.ictc_items where kind = 'chat' and board = p_room;
  delete from public.ictc_chat_rooms where id = p_room;
  if not found then raise exception 'CHAT_ROOM_NOT_FOUND'; end if;
end $$;

-- ---------- 아침 브리핑 (v6.6) ----------
-- 평일 07:00(한국 시간) 톡방마다 "오늘 일정 + 소방 뉴스 5개" 글을 'SAIL AI' 이름으로 올린다(v6.25, 이전 '브리핑').
-- 글 id 는 brief-<톡방>-<날짜> 하나뿐이라 몇 번 불러도 하루 한 번만 올라간다. 톡방 ↔ 대시보드는 이름이 같은 것으로 잇고, 없으면 main.
create or replace function public.ictc_dt(p text)
returns date language plpgsql immutable set search_path = public, extensions as $$
begin return nullif(p, '')::date; exception when others then return null; end $$;

-- 소방 뉴스(v6.12): GitHub Actions(fire-news.yml)가 평일 아침 골라 넣는다. anon 은 못 읽고(RLS), 브리핑 함수가 읽어 글에 붙인다
create table if not exists public.ictc_news (day date primary key, items jsonb not null default '[]'::jsonb, updated_at timestamptz not null default now());
alter table public.ictc_news enable row level security;
revoke all on public.ictc_news from anon, authenticated;
create or replace function public.ictc_news_set(p_day date, p_items jsonb)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare r record; cnt int := 0; b text; mid text;
begin
  insert into public.ictc_news (day, items, updated_at) values (p_day, coalesce(p_items, '[]'::jsonb), now())
  on conflict (day) do update set items = excluded.items, updated_at = now();
  -- 이미 올라간 그날 자동 브리핑 글의 본문을 뉴스가 붙은 문장으로 바꾼다(id 그대로 → 읽음 상태 유지)
  for r in select id, name from public.ictc_chat_rooms loop
    mid := 'brief-' || r.id || '-' || to_char(p_day, 'YYYYMMDD');
    if exists (select 1 from public.ictc_items where id = mid and kind = 'chat') then
      select id into b from public.ictc_boards where name = r.name limit 1; b := coalesce(b, 'main');
      update public.ictc_items set data = data || jsonb_build_object('text', public.ictc_briefing_text(b, r.name, p_day, false)) where id = mid and kind = 'chat';
      cnt := cnt + 1;
    end if;
  end loop;
  return cnt;
end $$;

drop function if exists public.ictc_briefing_text(text, text, date);
drop function if exists public.ictc_chat_briefing(date);
create or replace function public.ictc_briefing_text(p_board text, p_room_name text, p_date date, p_manual boolean default false)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  dow text[] := array['일','월','화','수','목','금','토'];
  txt text := ''; r record; d date; n int; tot int; k int; line text; news jsonb;
begin
  txt := '📋 ' || extract(month from p_date)::int || '월 ' || extract(day from p_date)::int || '일(' || dow[extract(dow from p_date)::int + 1] || ') 아침 브리핑 · ' || p_room_name || (case when p_manual then ' · 수동 게시' else '' end);
  d := p_date;
  select count(*) into n from public.ictc_items i where i.kind = 'schedule' and i.board = p_board
    and public.ictc_dt(i.data->>'date') <= d and coalesce(public.ictc_dt(i.data->>'endDate'), public.ictc_dt(i.data->>'date')) >= d
    and coalesce(i.data->>'cancelled', '') not in ('true', '1');   -- 취소된 일정은 건수에서 뺀다(목록 맨 뒤에 [취소] 로 표시, v6.23)
  select count(*) into tot from public.ictc_items i where i.kind = 'schedule' and i.board = p_board
    and public.ictc_dt(i.data->>'date') <= d and coalesce(public.ictc_dt(i.data->>'endDate'), public.ictc_dt(i.data->>'date')) >= d;   -- 취소 포함 전체(… 외 n건 계산용)
  txt := txt || E'\n오늘 일정 ' || n || '건';
  k := 0;
  for r in
    select i.data as it,
           (coalesce(i.data->'tags', jsonb_build_array(i.data->'tag')) @> '["주요업무"]'::jsonb) as major,
           (coalesce(i.data->>'cancelled', '') in ('true', '1')) as cancelled,
           public.ictc_dt(i.data->>'date') as sd, coalesce(public.ictc_dt(i.data->>'endDate'), public.ictc_dt(i.data->>'date')) as ed
      from public.ictc_items i where i.kind = 'schedule' and i.board = p_board
       and public.ictc_dt(i.data->>'date') <= d and coalesce(public.ictc_dt(i.data->>'endDate'), public.ictc_dt(i.data->>'date')) >= d
     order by cancelled, major desc, coalesce(i.data->>'start', '') , i.data->>'title'
  loop
    k := k + 1;
    if k > 8 then txt := txt || E'\n … 외 ' || (tot - 8) || '건'; exit; end if;
    line := ' ' || coalesce(nullif(r.it->>'start', ''), '종일') || ' ' || (case when r.major then '★ ' else '' end) || (case when r.cancelled then '[취소] ' else '' end) || coalesce(r.it->>'title', '');
    if coalesce(r.it->>'place', '') <> '' then line := line || ' · ' || (r.it->>'place'); end if;
    if coalesce(r.it->>'owner', '') <> '' then line := line || ' · ' || (r.it->>'owner'); end if;
    if r.ed > r.sd then line := line || ' (' || (d - r.sd + 1) || '/' || (r.ed - r.sd + 1) || '일차)'; end if;
    txt := txt || E'\n' || line;
  end loop;
  -- 소방 뉴스(전날 07:00~당일 07:00, DB 안 수집 또는 GitHub Actions 가 골라 ictc_news 에 넣음). 없으면 이 절은 생략
  select items into news from public.ictc_news where day = p_date;
  if news is not null and jsonb_array_length(news) > 0 then
    txt := txt || E'\n소방 뉴스'; k := 0;
    for r in select value as it from jsonb_array_elements(news) loop
      k := k + 1; if k > 5 then exit; end if;
      txt := txt || E'\n ' || k || '. ' || coalesce(r.it->>'title', '') || ' (' || coalesce(r.it->>'press', '') || ') ' || coalesce(r.it->>'url', '');
    end loop;
  end if;
  return txt;
end $$;

-- p_manual=true(관리자 '브리핑 테스트'): 하루 한 번 제한 없이 매번 새 글(id 에 시각 포함)로 올리고, 자동 08:00 게시에는 영향 없음
create or replace function public.ictc_chat_briefing(p_date date default null, p_manual boolean default false)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare d date := coalesce(p_date, (now() at time zone 'Asia/Seoul')::date); r record; b text; mid text; cnt int := 0; txt text;
begin
  for r in select id, name from public.ictc_chat_rooms order by sort loop
    mid := 'brief-' || r.id || '-' || to_char(d, 'YYYYMMDD') || (case when p_manual then '-m' || (extract(epoch from clock_timestamp()) * 1000)::bigint else '' end);
    if not p_manual and exists (select 1 from public.ictc_items where id = mid) then continue; end if;
    select id into b from public.ictc_boards where name = r.name limit 1; b := coalesce(b, 'main');
    txt := public.ictc_briefing_text(b, r.name, d, p_manual);
    insert into public.ictc_items (id, kind, board, data, updated_at)
    values (mid, 'chat', r.id, jsonb_build_object('id', mid, 'text', txt, 'name', 'SAIL AI', 'dev', 'bot', 'bot', true,
            'created', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')), now());
    delete from public.ictc_items where kind = 'chat' and board = r.id and id not in (
      select id from public.ictc_items where kind = 'chat' and board = r.id order by updated_at desc limit 300);
    cnt := cnt + 1;
  end loop;
  if not p_manual and cnt > 0 then begin perform public.ictc_push_kick(d); exception when others then null; end; end if;   -- 상태표시줄 알림(웹 푸시) 발송 요청. 실패해도 브리핑은 그대로
  return cnt;
end $$;

-- 화면이 부르는 보충 게시: 예약 실행이 어떤 이유로 안 돌았을 때 7시 이후 처음 연 사람의 화면이 대신 올린다(평일 · 한국 시간)
create or replace function public.ictc_chat_briefing_post(p_pin text)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare t timestamp := now() at time zone 'Asia/Seoul';
begin
  perform public.ictc_require_view(p_pin);
  if extract(isodow from t) >= 6 or extract(hour from t) < 7 then return 0; end if;
  return public.ictc_chat_briefing(t::date);
end $$;

-- 관리자가 지금 바로 올리기(테스트·수동): 요일·시각 조건 없이 오늘 것이 없는 톡방에 올린다
create or replace function public.ictc_chat_briefing_now(p_edit_pin text)
returns int language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  return public.ictc_chat_briefing((now() at time zone 'Asia/Seoul')::date, true);
end $$;

-- ---------- 아침 브리핑 푸시 알림 (v6.24, 웹 푸시) ----------
-- 기기(폰·PC 브라우저)가 '알림 받기'를 켜면 구독 정보를 ictc_push 에 저장한다. 07:00 브리핑 게시 직후 ictc_push_kick() 이 GitHub Actions(briefing-push.yml)를
-- repository_dispatch 로 깨우고, Actions 가 기기마다 웹 푸시(VAPID)를 보낸다. 서명 키는 ictc_kv 에 있고(anon 접근 불가), Actions 가 첫 실행 때 만든다.
-- ictc_kv: 서버 전용 작은 설정 저장소(VAPID 키 · GitHub 토큰). anon 은 읽을 수 없다. 공개 키만 ictc_push_key() 로 내보낸다.
create table if not exists public.ictc_kv (k text primary key, v text not null, updated_at timestamptz not null default now());
alter table public.ictc_kv enable row level security;
revoke all on public.ictc_kv from anon, authenticated;
create table if not exists public.ictc_push (
  endpoint text primary key, sub jsonb not null, room text not null, board text, ua text,
  created_at timestamptz not null default now(), last_ok timestamptz, fails int not null default 0);
alter table public.ictc_push enable row level security;
revoke all on public.ictc_push from anon, authenticated;
create table if not exists public.ictc_push_sent (day date not null, endpoint text not null, sent_at timestamptz not null default now(), primary key (day, endpoint));
alter table public.ictc_push_sent enable row level security;
revoke all on public.ictc_push_sent from anon, authenticated;

-- 공개 키(없으면 null → 화면은 알림 버튼을 숨긴다)
create or replace function public.ictc_push_key()
returns text language sql security definer stable set search_path = public, extensions as $$
  select v from public.ictc_kv where k = 'vapid_public';
$$;
-- 구독 저장: 조회 PIN + 톡방 입장코드를 확인한 기기만. 같은 endpoint 면 톡방·시각만 갱신
create or replace function public.ictc_push_subscribe(p_pin text, p_room text, p_code text, p_sub jsonb, p_ua text default null)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare b text;
begin
  perform public.ictc_require_view(p_pin); perform public.ictc_chat_check(p_room, p_code);
  if coalesce(p_sub->>'endpoint', '') !~ '^https://' or length(p_sub::text) > 4000 then raise exception 'PUSH_SUB_INVALID'; end if;
  select x.id into b from public.ictc_boards x join public.ictc_chat_rooms r on r.name = x.name where r.id = p_room limit 1;
  insert into public.ictc_push (endpoint, sub, room, board, ua) values (p_sub->>'endpoint', p_sub, p_room, coalesce(b, 'main'), left(p_ua, 200))
  on conflict (endpoint) do update set sub = excluded.sub, room = excluded.room, board = excluded.board, ua = excluded.ua, fails = 0;
end $$;
-- 구독 해제: endpoint 를 아는 기기 자신만 할 수 있는 일이므로 PIN 검사 없음
create or replace function public.ictc_push_unsubscribe(p_endpoint text)
returns void language sql security definer set search_path = public, extensions as $$
  delete from public.ictc_push where endpoint = p_endpoint;
$$;
-- GitHub Actions 깨우기(pg_net). ictc_kv 의 github_pat(담당자가 SQL Editor 로 넣음) 이 없으면 아무것도 안 함 → 그때는 Actions 의 예약 실행(07:03 KST)이 대신 보낸다
create or replace function public.ictc_push_kick(p_day date default null)
returns bigint language plpgsql security definer set search_path = public, extensions as $$
declare tok text; repo text; rid bigint;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') then return null; end if;
  if not exists (select 1 from public.ictc_push) then return null; end if;
  select v into tok from public.ictc_kv where k = 'github_pat'; select v into repo from public.ictc_kv where k = 'github_repo';
  if coalesce(tok, '') = '' then return null; end if;
  rid := net.http_post('https://api.github.com/repos/' || coalesce(repo, 'kwonyujin119/test2') || '/dispatches',
    jsonb_build_object('event_type', 'briefing-push', 'client_payload', jsonb_build_object('day', to_char(coalesce(p_day, (now() at time zone 'Asia/Seoul')::date), 'YYYY-MM-DD'))),
    '{}'::jsonb,
    jsonb_build_object('Authorization', 'Bearer ' || tok, 'Accept', 'application/vnd.github+json', 'User-Agent', 'SAIL41-briefing', 'X-GitHub-Api-Version', '2022-11-28'), 10000);
  return rid;
end $$;

-- ---------- 소방 뉴스 수집을 DB 안에서 (v6.13, pg_net) ----------
-- GitHub 예약이 돌지 않는 날에도 뉴스가 붙도록, Supabase 의 pg_net 으로 Google 뉴스 RSS 를 받아 SQL 이 직접 3개를 고른다.
-- 순위 기준은 server/fire_news.py 와 같다(주요 언론사 ×3 + 그 밖 ×1 + 기사 수 ×0.3 + 사고·인명 +3, 해외 −6, 행사·홍보 −4).
create table if not exists public.ictc_news_req (day date not null, q text not null, req_id bigint not null, created_at timestamptz not null default now());
alter table public.ictc_news_req enable row level security;
revoke all on public.ictc_news_req from anon, authenticated;

-- RSS 문서들(xml 배열)에서 창 안 기사를 모아 5개를 고른다(소방 정책 최우선, 인천 사건·정책 가점). 순수 함수라 로컬에서도 검사할 수 있다
create or replace function public.ictc_news_rank(p_docs xml[], p_day date)
returns jsonb language plpgsql set search_path = public, extensions as $$
declare
  w_start timestamptz := ((p_day - 1)::timestamp + interval '7 hours') at time zone 'Asia/Seoul';   -- 전날 07:00 ~ 당일 07:00 (24시간)
  w_end   timestamptz := (p_day::timestamp + interval '7 hours') at time zone 'Asia/Seoul';
  major text[] := array['연합뉴스','KBS','MBC','SBS','YTN','JTBC','조선일보','중앙일보','동아일보','한겨레','경향신문','뉴시스','뉴스1','한국일보','서울신문','국민일보','세계일보','문화일보','매일경제','한국경제','연합뉴스TV','MBN','TV조선','채널A'];
  foreign_w text[] := array['홍콩','중국','일본','미국','대만','영국','프랑스','독일','러시아','우크라이나','인도','호주','캐나다','유럽','해외','베트남','태국','필리핀','인도네시아','이스라엘','이란','터키','튀르키예','브라질','멕시코','뉴욕','도쿄','파리','런던'];
  pr_w text[] := array['개최','성황리','훈련','캠페인','협약','MOU','홍보','간담회','위촉','수여','표창','방문','시상','발대식','점검','교육 실시','행사','기념','업무협약','워크숍','세미나','봉사','전달','기부','후원','성료','체험','견학','신고식','승진','격려','우승','대회','페스티벌','완공식','부스','교실','실습','추모식','안전지도','운영','강조의 달','실증','맞손'];
  policy_w text[] := array['소방청','정부','국회','행정안전부','행안부','법안','법률','입법','교부세','국비','처우','정원','제도','승격','대통령','장관','국정감사','국감','정책','수당','연금','공무상','국회의원'];   -- 소방 정책(국가 단위) +80 = 최우선. 지역 소방서 '대책 추진'·'인력 양성' 보도자료는 정책 아님(대책·인력·조직 같은 흔한 말 제외). '예산' 은 예산군 제외, '의원' 은 시·도·구·지방의원 제외(아래 정규식)
  relevant_w text[] := array['소방','화재','119','구급','구조','산불','폭발','진화','대피','방화','소화기','큰불','불이','불길','불에','불로','불,','불…','화상','붕괴','참사'];   -- 하나도 없으면 소방 기사가 아님 −50
  inc_w text[] := array['화재','불','사망','숨져','순직','부상','구조','대피','폭발','붕괴','사고','진화','전소','화상','참사','이송','인명'];
  other_w text[] := array['울산','대전','부산','대구','광주','세종','강원','충북','충남','전북','전남','경북','경남','제주','춘천','원주','청주','천안','전주','목포','포항','창원','김해','진주','구미','경주','여수','순천','군산','익산','장수','사천','통영','거제','안동','강릉','속초'];   -- 다른 지역의 지역 사고 −5
  nat_w text[] := array['사망','숨져','순직','참사','대형','전국','잇따라','동시다발','소방청','정부','국회','행정안전부','법안','개정','예산','처우','인력'];   -- 전국적 사건·정책 +3/개(최대 9)
  city_w text[] := array['인천'];   -- 시 단위: 사건·정책 가점(+50)
  gu_w text[] := array['부평','계양','미추홀','연수구','남동구','송도','영종','청라','검단','강화군','강화도','옹진','인천공항','인천항'];   -- 구 단위: 사건만 최우선, 정책·행사는 보통 기사
  death_w text[] := array['사망','숨져','숨진','숨졌','순직','참사'];   -- 사망 +6
  trivia_w text[] := array['소동','해프닝','뱀','고양이','강아지','개구리','벌집','말벌','동물','구출 작전','열쇠'];   -- 가벼운 해프닝 −10
  opinion_w text[] := array['시론','칼럼','사설','기고','논설','인터뷰','기자수첩'];   -- 의견·칼럼 −6
  noharm_w text[] := array['인명피해 없','인명 피해 없','다친 사람 없','부상자 없'];   -- 인명피해 없는 사고 −3(인천 제외)
  v_pr boolean; v_inc boolean; v_city boolean; v_gu boolean; v_policy boolean; v_incheon boolean; picked_cl int[] := array[]::int[];
  stop_w text[] := array['소방','소방관','소방서','소방청','소방본부','화재','불','발생','관련','오늘','내일','어제','속보','단독','영상','사진','종합','기자','뉴스','인명피해','없어','없음','만에','추정','원인','조사','당국','경찰','긴급','현장','오전','오후','새벽','시간'];
  doc xml; it xml; v_t text; v_l text; v_p text; v_pd text; v_ts timestamptz; v_tok text[]; r record; c record; best int; k int; out jsonb := '[]'::jsonb; rep record; titles text; s numeric; n_major int; n_press int; n_items int;
begin
  create temp table if not exists tmp_news (id serial, title text, press text, url text, ts timestamptz, tok text[], cl int) on commit drop;
  create temp table if not exists tmp_cl (id serial, tok text[]) on commit drop;
  delete from tmp_news; delete from tmp_cl;
  foreach doc in array coalesce(p_docs, array[]::xml[]) loop
    for it in select unnest(xpath('/rss/channel/item', doc)) loop
      v_t := (xpath('/item/title/text()', it))[1]::text; v_l := (xpath('/item/link/text()', it))[1]::text; v_p := coalesce((xpath('/item/source/text()', it))[1]::text, '');   -- 조각(xml)에는 절대 경로로
      v_pd := (xpath('/item/pubDate/text()', it))[1]::text;
      if v_t is null or v_l is null or v_pd is null or v_t = '' then continue; end if;
      if v_p = '' and position(' - ' in v_t) > 0 then v_p := trim(substring(v_t from '.* - (.*)$')); end if;
      if position(' - ' in v_t) > 0 then v_t := trim(regexp_replace(v_t, '^(.*) - .*$', '\1')); end if;   -- 마지막 ' - 언론사' 만 떼어냄(FPN-소방방재신문 처럼 하이픈 든 이름도). Python rsplit 과 같음
      v_t := regexp_replace(replace(replace(replace(replace(replace(v_t, '&amp;', '&'), '&gt;', '>'), '&lt;', '<'), '&quot;', '"'), '&#39;', ''''), '\s*>\s*뉴스\s*$', '');   -- 이중 이스케이프·꼬리말 정리
      begin v_ts := (regexp_replace(trim(regexp_replace(v_pd, '^[A-Za-z]+,\s*', '')), '\s+(GMT|UTC|\+0000)$', ''))::timestamp at time zone 'UTC';
      exception when others then continue; end;
      if v_ts < w_start or v_ts >= w_end then continue; end if;
      if exists (select 1 from tmp_news x where x.title = v_t and x.press = v_p) then continue; end if;
      -- 같은 뜻 통일 → 단어 추출 → 숫자·단위 제외 → 불용어(조사 붙은 꼴 포함) 제외 → 앞 3자
      v_tok := array(select distinct t from (
                 select case when sp.s is null then left(m[1], 2) else left(m[1], length(sp.s) + 2) end as t   -- 앞 2자(불용어로 시작하면 불용어+2자: 화재위험경보→화재위험)
                   from regexp_matches(regexp_replace(regexp_replace(regexp_replace(v_t, '다쳤|다쳐', '부상', 'g'), '숨졌|숨져|숨진', '사망', 'g'), '불길|진압', '진화', 'g'), '([가-힣A-Za-z0-9]{2,})', 'g') m
                   left join lateral (select st from unnest(stop_w) st where length(st) >= 2 and m[1] like st || '%' order by length(st) desc limit 1) sp(s) on true
                  where m[1] !~ '^\d+(명|시간|분|건|일|층|대|곳|여|차|호|%)?$' and not exists (select 1 from unnest(stop_w) st where m[1] = st)
                    and (sp.s is null or length(m[1]) > length(sp.s) + 2)   -- 화재로·소방관이 같은 조사 붙은 꼴 제외
                 union
                 select m[1] from regexp_matches(regexp_replace(regexp_replace(regexp_replace(v_t, '다쳤|다쳐', '부상', 'g'), '숨졌|숨져|숨진', '사망', 'g'), '불길|진압', '진화', 'g'), '([가-힣]{6,})', 'g') m   -- 긴 복합어는 통째로도(뽑을 때 중복 제거용)
               ) x);
      insert into tmp_news (title, press, url, ts, tok) values (v_t, v_p, v_l, v_ts, v_tok);
    end loop;
  end loop;
  -- 같은 사건 묶기: 단어 2개 이상 겹치고 1/5 이상, 또는 3개 이상 겹침
  for r in select * from tmp_news order by ts desc loop
    best := null;
    for c in select * from tmp_cl order by id loop
      k := cardinality(array(select unnest(r.tok) intersect select unnest(c.tok)));   -- 묶음의 '첫 기사' 단어와 비교(눈덩이 방지)
      if cardinality(r.tok) > 0 and ((k >= 2 and k::numeric / greatest(cardinality(array(select unnest(r.tok) union select unnest(c.tok))), 1) >= 0.2) or k >= 3) then best := c.id; exit; end if;
    end loop;
    if best is null then insert into tmp_cl (tok) values (r.tok) returning id into best; end if;
    update tmp_news set cl = best where id = r.id;
  end loop;
  -- 점수
  for c in
    select cl, string_agg(title, ' / ') as titles, count(distinct press) as n_press, count(*) as n_items,
           count(distinct press) filter (where exists (select 1 from unnest(major) m where press like '%' || m || '%')) as n_major, max(ts) as last_ts
      from tmp_news group by cl
  loop
    s := c.n_major * 3 + (c.n_press - c.n_major) * 1 + c.n_items * 0.3;
    v_pr := exists (select 1 from unnest(pr_w) w where c.titles like '%' || w || '%');
    v_inc := (not v_pr) and exists (select 1 from unnest(inc_w) w where c.titles like '%' || w || '%');
    if v_pr then s := s - 4; elsif v_inc then s := s + 3; end if;
    if exists (select 1 from unnest(foreign_w) w where c.titles like '%' || w || '%') then s := s - 15; end if;   -- 해외 사건은 사망·참사라도 뒤로
    v_city := exists (select 1 from unnest(city_w) w where c.titles like '%' || w || '%'); v_gu := exists (select 1 from unnest(gu_w) w where c.titles like '%' || w || '%');
    v_policy := exists (select 1 from unnest(policy_w) w where c.titles like '%' || w || '%') or c.titles ~ '(^|[^시도구방])의원|예산($|[^군])';   -- 소방 정책(행사 단어가 섞여도 정책)
    if v_policy then s := s + 80; end if;   -- 정책 최우선
    if not exists (select 1 from unnest(relevant_w) w where c.titles like '%' || w || '%') then s := s - 50; end if;   -- 소방 단어가 없는 엉뚱한 기사
    v_incheon := (v_inc and (v_city or v_gu)) or (v_city and not v_pr and exists (select 1 from unnest(relevant_w) w where c.titles like '%' || w || '%'));   -- 인천 사건(구 단위 포함)·인천시·인천소방본부 단위 소방 소식(행사·홍보 제외)만 가점. 구 단위 정책·행사, 소방과 무관한 인천 기사는 아님
    if v_incheon then s := s + 50;
    elsif (not v_city and not v_gu) and exists (select 1 from unnest(other_w) w where c.titles like '%' || w || '%') then s := s - 8; end if;
    if v_inc and exists (select 1 from unnest(death_w) w where c.titles like '%' || w || '%') then s := s + 6; end if;   -- 사망 추가 가점(사고 기사만)
    if exists (select 1 from unnest(trivia_w) w where c.titles like '%' || w || '%') then s := s - 10; end if;   -- 해프닝 감점
    if exists (select 1 from unnest(opinion_w) w where c.titles like '%' || w || '%') then s := s - 6; end if;   -- 칼럼·시론 감점
    if not v_incheon and exists (select 1 from unnest(noharm_w) w where c.titles like '%' || w || '%') then s := s - 3; end if;   -- 인명피해 없는 사고(인천 제외) 소폭 감점
    s := s + least(3, (select count(*) from unnest(nat_w) w where c.titles like '%' || w || '%')) * 3;
    insert into tmp_news (title, press, url, ts, tok, cl) values ('__score__', s::text, c.last_ts::text, c.last_ts, null, c.cl);
  end loop;
  k := 0;
  for c in select cl, press::numeric as score, ts as last_ts from tmp_news where title = '__score__' order by press::numeric desc, ts desc loop
    if k >= 5 then exit; end if;
    -- 이미 뽑은 사건과 긴 복합어(6자 이상: 화재위험경보 등)를 공유하면 같은 사건의 다른 지역판 → 건너뜀
    if exists (select 1 from tmp_cl a join tmp_cl b on b.id = c.cl where a.id = any(picked_cl)
                 and exists (select 1 from unnest(a.tok) t where length(t) >= 6 and t = any(b.tok))) then continue; end if;
    picked_cl := picked_cl || c.cl; k := k + 1;
    select title, press, url, ts into rep from tmp_news x where x.cl = c.cl and x.title <> '__score__'
      order by coalesce((select min(i) from unnest(major) with ordinality as m(name, i) where x.press like '%' || m.name || '%'), 99), ts desc limit 1;
    out := out || jsonb_build_object('title', rep.title, 'press', rep.press, 'url', rep.url, 'time', to_char(rep.ts at time zone 'Asia/Seoul', 'HH24:MI'),
                  'outlets', (select count(distinct press) from tmp_news x where x.cl = c.cl and x.title <> '__score__'));
  end loop;
  return out;
end $$;

-- URL 인코딩(한글 검색어). pg_net 은 주소를 그대로 보내므로 직접 %XX 로 바꾼다
create or replace function public.ictc_urlencode(p text)
returns text language sql immutable set search_path = public, extensions as $$
  select string_agg(case when chr(get_byte(b, i)) ~ '^[A-Za-z0-9._~-]$' then chr(get_byte(b, i)) else '%' || upper(lpad(to_hex(get_byte(b, i)), 2, '0')) end, '' order by i)
    from (select convert_to(p, 'UTF8') as b) s, generate_series(0, length(convert_to(p, 'UTF8')) - 1) as i;
$$;

-- 1) RSS 요청 보내기(pg_net, 비동기). 결과는 net._http_response 에 쌓인다
create or replace function public.ictc_news_fetch(p_day date default null)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare d date := coalesce(p_day, (now() at time zone 'Asia/Seoul')::date); q text; rid bigint; cnt int := 0;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') then return 0; end if;
  delete from public.ictc_news_req where day < d - 2;
  foreach q in array array['소방', '소방관', '화재', '소방서 구조', '인천 소방'] loop
    rid := net.http_get('https://news.google.com/rss/search?q=' || public.ictc_urlencode(q) || '&hl=ko&gl=KR&ceid=KR:ko',
                        '{}'::jsonb, '{"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0 Safari/537.36", "Accept-Language": "ko-KR,ko;q=0.9"}'::jsonb, 15000);
    insert into public.ictc_news_req (day, q, req_id) values (d, q, rid); cnt := cnt + 1;
  end loop;
  return cnt;
end $$;

-- 2) 받은 응답으로 3개를 고르고 ictc_news 에 넣어 오늘 브리핑에 붙인다. 응답이 아직 없으면 0
create or replace function public.ictc_news_pick(p_day date default null)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare d date := coalesce(p_day, (now() at time zone 'Asia/Seoul')::date); docs xml[] := array[]::xml[]; r record; x xml; picked jsonb;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') then return 0; end if;
  for r in execute 'select r.content from public.ictc_news_req q join net._http_response r on r.id = q.req_id where q.day = $1 and r.status_code = 200' using d loop
    begin x := r.content::xml; docs := docs || x; exception when others then continue; end;
  end loop;
  if cardinality(docs) = 0 then return 0; end if;
  picked := public.ictc_news_rank(docs, d);
  if jsonb_array_length(picked) = 0 then return 0; end if;
  perform public.ictc_news_set(d, picked);
  return jsonb_array_length(picked);
end $$;

-- ---------- 카카오톡 '나와의 채팅' 자동 공유 (v6.27, pg_net) ----------
-- 관리자가 앱에서 카카오 로그인으로 한 번 연결하면(REST API 키 + 인가 코드), DB 가 토큰을 받아 ictc_kv 에 둔다(anon 접근 불가, 화면에 돌려주지 않음).
-- 평일 06:58 토큰 갱신 → 07:04 오늘 브리핑(지휘역량강화센터 톡방 자동 글)을 '나와의 채팅'으로 보냄(07:15 못 보냈으면 다시). 카카오 공식 API 는 남의 단톡방 자동 전송을 허용하지 않는다.
-- 요청 값은 pg_net 의 params(주소 뒤 ?a=b, 자동 인코딩)로 보낸다. 카카오 OAuth·메시지 API 는 POST 의 주소 매개변수도 받는다.
create or replace function public.ictc_kakao_kv(p_k text) returns text language sql stable security definer set search_path = public, extensions as $$
  select v from public.ictc_kv where k = p_k;
$$;
create or replace function public.ictc_kakao_put(p_k text, p_v text) returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_v is null then delete from public.ictc_kv where k = p_k;
  else insert into public.ictc_kv (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v, updated_at = now(); end if;
end $$;
-- 토큰 응답 받기(받은 요청이 있으면). 결과: 'none' | 'pending' | 'ok' | 'error'
create or replace function public.ictc_kakao_pick_token() returns text language plpgsql security definer set search_path = public, extensions as $$
declare rid bigint; st int; body text; j jsonb;
begin
  rid := nullif(public.ictc_kakao_kv('kakao_req_token'), '')::bigint; if rid is null then return 'none'; end if;
  execute 'select status_code, content from net._http_response where id = $1' into st, body using rid;
  if st is null then return 'pending'; end if;
  perform public.ictc_kakao_put('kakao_req_token', null);
  begin j := body::jsonb; exception when others then j := '{}'::jsonb; end;
  if st = 200 and j ? 'access_token' then
    perform public.ictc_kakao_put('kakao_access', j->>'access_token');
    perform public.ictc_kakao_put('kakao_access_exp', (now() + make_interval(secs => coalesce((j->>'expires_in')::int, 21599) - 120))::text);
    if j ? 'refresh_token' then
      perform public.ictc_kakao_put('kakao_refresh', j->>'refresh_token');
      perform public.ictc_kakao_put('kakao_refresh_exp', (now() + make_interval(secs => coalesce((j->>'refresh_token_expires_in')::int, 5184000)))::text);
    end if;
    perform public.ictc_kakao_put('kakao_status', 'connected');
    return 'ok';
  end if;
  perform public.ictc_kakao_put('kakao_status', 'error: ' || left(coalesce(j->>'error_description', j->>'msg', 'HTTP ' || st), 120));
  return 'error';
end $$;
-- 토큰 갱신 요청(비동기)
create or replace function public.ictc_kakao_refresh() returns bigint language plpgsql security definer set search_path = public, extensions as $$
declare rid bigint; k text := public.ictc_kakao_kv('kakao_rest_key'); r text := public.ictc_kakao_kv('kakao_refresh');
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') or k is null or r is null then return null; end if;
  rid := net.http_post('https://kauth.kakao.com/oauth/token', '{}'::jsonb,
    jsonb_build_object('grant_type', 'refresh_token', 'client_id', k, 'refresh_token', r),
    '{"Content-Type": "application/x-www-form-urlencoded;charset=utf-8"}'::jsonb, 10000);
  perform public.ictc_kakao_put('kakao_req_token', rid::text);
  return rid;
end $$;
-- 오늘 브리핑을 '나와의 채팅'으로(텍스트 2통: 일정 / 소방 뉴스). 결과 문자열을 돌려준다
create or replace function public.ictc_kakao_send(p_day date default null, p_force boolean default false) returns text language plpgsql security definer set search_path = public, extensions as $$
declare d date := coalesce(p_day, (now() at time zone 'Asia/Seoul')::date); dow text[] := array['일','월','화','수','목','금','토'];
  tok text; exp timestamptz; txt text; room text; app text; head text; sched text := ''; news text := ''; sec text := ''; ln text; t1 text; t2 text; ids text := ''; rid bigint; n int := 0;
  mid text; go text; nsched int := 0; nnews int := 0; msgs jsonb; o jsonb;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') or public.ictc_kakao_kv('kakao_refresh') is null then return 'NOT_CONNECTED'; end if;
  perform public.ictc_kakao_pick_token();
  if not p_force and public.ictc_kakao_kv('kakao_sent_day') = d::text then return 'ALREADY_SENT'; end if;
  tok := public.ictc_kakao_kv('kakao_access'); exp := nullif(public.ictc_kakao_kv('kakao_access_exp'), '')::timestamptz;
  if tok is null or exp is null or exp < now() then perform public.ictc_kakao_refresh(); return 'REFRESHING'; end if;
  select r.id into room from public.ictc_chat_rooms r order by r.sort limit 1;
  mid := 'brief-' || room || '-' || to_char(d, 'YYYYMMDD');
  select data->>'text' into txt from public.ictc_items where kind = 'chat' and id = mid;
  if txt is null and p_force then   -- 테스트(주말 등 자동 글이 없는 날): 그날 가장 최근 수동 게시(브리핑 테스트) 글
    select id, data->>'text' into mid, txt from public.ictc_items where kind = 'chat' and id like 'brief-' || room || '-' || to_char(d, 'YYYYMMDD') || '-m%' order by updated_at desc limit 1;
  end if;
  if txt is null then return 'NO_BRIEFING'; end if;
  app := rtrim(coalesce(public.ictc_kakao_kv('kakao_redirect'), 'https://kwonyujin119.github.io/test2/'), '/') || '/';
  head := 'SAIL AI 아침 브리핑 (' || extract(year from d)::int || '. ' || extract(month from d)::int || '. ' || extract(day from d)::int || '. ' || dow[extract(dow from d)::int + 1] || ')';
  foreach ln in array (string_to_array(txt, E'\n'))[2:] loop
    if ln like '소방 뉴스%' then sec := 'news'; continue; end if;
    if sec = 'news' then news := news || E'\n' || regexp_replace(regexp_replace(ln, '\s+https?://\S+\s*$', ''), '^\s+', ''); nnews := nnews + 1;
    else sched := sched || E'\n' || regexp_replace(ln, '^\s+', ''); if ln ~ '^\s' then nsched := nsched + 1; end if; end if;
  end loop;
  t1 := head || sched; if length(t1) > 195 then t1 := left(t1, 193) || '…'; end if;
  t2 := '소방 뉴스' || news; if length(t2) > 195 then t2 := left(t2, 193) || '…'; end if;
  -- v6.28: 첫 통은 이미지 카드(표지 + 「41망에서 직접 확인」 · 「이미지로 보기」). 이미지를 누르면 앱이 두 가지 중 고르게 한다. 이어서 일정 · 소방 뉴스 글
  go := app || '#brief=' || mid;
  msgs := jsonb_build_array(jsonb_build_object('object_type', 'feed',
      'content', jsonb_build_object('title', head, 'description', coalesce(nullif(substring(txt from '오늘 일정 \d+건'), ''), '오늘 일정') || case when nnews > 0 then ' · 소방 뉴스 ' || nnews || '개' else '' end,
        'image_url', app || 'assets/brief-cover.png', 'image_width', 800, 'image_height', 400, 'link', jsonb_build_object('web_url', go, 'mobile_web_url', go)),
      'buttons', jsonb_build_array(
        jsonb_build_object('title', '41플랫폼에서 직접 보기', 'link', jsonb_build_object('web_url', go || '&v=chat', 'mobile_web_url', go || '&v=chat')),
        jsonb_build_object('title', '이미지 바로 보기', 'link', jsonb_build_object('web_url', go || '&v=img', 'mobile_web_url', go || '&v=img')))),
    jsonb_build_object('object_type', 'text', 'text', t1, 'link', jsonb_build_object('web_url', go || '&v=chat', 'mobile_web_url', go || '&v=chat'), 'button_title', '41플랫폼에서 보기'));
  if news <> '' then msgs := msgs || jsonb_build_array(jsonb_build_object('object_type', 'text', 'text', t2, 'link', jsonb_build_object('web_url', go || '&v=chat', 'mobile_web_url', go || '&v=chat'), 'button_title', '41플랫폼에서 보기')); end if;
  for o in select value from jsonb_array_elements(msgs) loop
    rid := net.http_post('https://kapi.kakao.com/v2/api/talk/memo/default/send', '{}'::jsonb,
      jsonb_build_object('template_object', o::text),
      jsonb_build_object('Authorization', 'Bearer ' || tok, 'Content-Type', 'application/x-www-form-urlencoded;charset=utf-8'), 10000);
    ids := ids || case when ids = '' then '' else ',' end || rid; n := n + 1;
  end loop;
  perform public.ictc_kakao_put('kakao_req_send', ids); perform public.ictc_kakao_put('kakao_sent_day', d::text); perform public.ictc_kakao_put('kakao_sent_at', now()::text);
  return 'SENT ' || n;
end $$;
-- 관리자: 연결(인가 코드 → 토큰 요청). 토큰은 몇 초 뒤 ictc_kakao_status 가 받아 둔다
create or replace function public.ictc_kakao_setup(p_edit_pin text, p_rest_key text, p_code text, p_redirect text) returns text language plpgsql security definer set search_path = public, extensions as $$
declare rid bigint;
begin
  perform public.ictc_require_edit(p_edit_pin);
  if not exists (select 1 from pg_extension where extname = 'pg_net') then raise exception 'PG_NET_MISSING'; end if;
  if coalesce(p_rest_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'KAKAO_KEY_INVALID'; end if;
  if coalesce(p_code, '') = '' or length(p_code) > 512 or coalesce(p_redirect, '') !~ '^https://[^ ]{3,200}$' then raise exception 'KAKAO_CODE_INVALID'; end if;
  perform public.ictc_kakao_put('kakao_rest_key', p_rest_key); perform public.ictc_kakao_put('kakao_redirect', p_redirect);
  rid := net.http_post('https://kauth.kakao.com/oauth/token', '{}'::jsonb,
    jsonb_build_object('grant_type', 'authorization_code', 'client_id', p_rest_key, 'redirect_uri', p_redirect, 'code', p_code),
    '{"Content-Type": "application/x-www-form-urlencoded;charset=utf-8"}'::jsonb, 10000);
  perform public.ictc_kakao_put('kakao_req_token', rid::text); perform public.ictc_kakao_put('kakao_status', 'waiting');
  return 'OK';
end $$;
-- 관리자: 상태(토큰 값은 돌려주지 않는다). 마지막 발송 결과도 함께
create or replace function public.ictc_kakao_status(p_edit_pin text) returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare ids text; i text; st int; body text; res text := '';
begin
  perform public.ictc_require_edit(p_edit_pin);
  if exists (select 1 from pg_extension where extname = 'pg_net') then
    perform public.ictc_kakao_pick_token();
    ids := public.ictc_kakao_kv('kakao_req_send');
    if coalesce(ids, '') <> '' then
      foreach i in array string_to_array(ids, ',') loop
        execute 'select status_code, content from net._http_response where id = $1' into st, body using i::bigint;
        res := res || case when res = '' then '' else ' · ' end || case when st is null then '응답 기다리는 중' when st = 200 then '보냄' else '실패(' || st || ' ' || left(coalesce(body, ''), 80) || ')' end;
      end loop;
      if res <> '' and res !~ '기다리는' then perform public.ictc_kakao_put('kakao_last_result', res); end if;
    end if;
  end if;
  return jsonb_build_object('pg_net', exists (select 1 from pg_extension where extname = 'pg_net'), 'connected', public.ictc_kakao_kv('kakao_refresh') is not null,
    'status', public.ictc_kakao_kv('kakao_status'), 'refresh_exp', public.ictc_kakao_kv('kakao_refresh_exp'), 'sent_day', public.ictc_kakao_kv('kakao_sent_day'),
    'sent_at', public.ictc_kakao_kv('kakao_sent_at'), 'last_result', coalesce(nullif(res, ''), public.ictc_kakao_kv('kakao_last_result')));
end $$;
-- 관리자: 지금 보내기(테스트). 토큰이 낡았으면 갱신을 요청하고 'REFRESHING' → 화면이 몇 초 뒤 다시 부른다
create or replace function public.ictc_kakao_test(p_edit_pin text) returns text language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  return public.ictc_kakao_send(null, true);
end $$;
-- 관리자: 연결 끊기(카카오 토큰·키를 DB 에서 지움)
create or replace function public.ictc_kakao_off(p_edit_pin text) returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  delete from public.ictc_kv where k like 'kakao\_%';
end $$;

-- 예약 실행(pg_cron): 평일 07:00 KST = UTC 일~목 22:00. 확장이 없으면(로컬 PostgreSQL·사전 검사) 건너뛴다.
-- Supabase 에서 create extension 이 거부되면 대시보드 → Database → Extensions 에서 pg_cron 을 켜고 이 파일을 한 번 더 실행하면 등록된다.
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then raise notice 'pg_cron 을 만들지 못했습니다(%). 대시보드에서 켠 뒤 다시 실행하세요.', sqlerrm;
  end;
  begin
    create extension if not exists pg_net;
  exception when others then raise notice 'pg_net 을 만들지 못했습니다(%). 대시보드 → Database → Extensions 에서 pg_net 을 켜면 뉴스가 DB 안에서 수집됩니다.', sqlerrm;
  end;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname in ('sail41-briefing', 'sail41-news-fetch-1', 'sail41-news-fetch-2', 'sail41-news-pick-1', 'sail41-news-pick-2', 'sail41-kakao-refresh', 'sail41-kakao-send', 'sail41-kakao-send-2');
    perform cron.schedule('sail41-kakao-refresh', '58 21 * * 0-4', 'select public.ictc_kakao_refresh()');   -- 06:58 KST 카카오 토큰 갱신
    perform cron.schedule('sail41-kakao-send',    '4 22 * * 0-4',  'select public.ictc_kakao_send()');      -- 07:04 '나와의 채팅'으로 브리핑
    perform cron.schedule('sail41-kakao-send-2',  '15 22 * * 0-4', 'select public.ictc_kakao_send()');      -- 07:15 못 보냈으면 다시(이미 보냈으면 그냥 끝)
    perform cron.schedule('sail41-news-fetch-1', '45 21 * * 0-4', 'select public.ictc_news_fetch()');   -- 06:45 KST RSS 요청
    perform cron.schedule('sail41-news-pick-1',  '57 21 * * 0-4', 'select public.ictc_news_pick()');    -- 06:57 고르기 → 07:00 브리핑에 실림
    perform cron.schedule('sail41-briefing',     '0 22 * * 0-4',  'select public.ictc_chat_briefing()'); -- 07:00 브리핑
    perform cron.schedule('sail41-news-fetch-2', '1 22 * * 0-4',  'select public.ictc_news_fetch()');   -- 07:01 창(07:00까지) 완성용 재요청
    perform cron.schedule('sail41-news-pick-2',  '12 22 * * 0-4', 'select public.ictc_news_pick()');    -- 07:12 다시 골라 브리핑 본문 갱신
    raise notice 'pg_cron 예약 등록: 브리핑 07:00 · 뉴스 06:45/06:57/07:01/07:12 (KST)';
  end if;
end $$;

-- ---------- 첨부파일 저장소 (Supabase Storage, v6.1 · 일정·업무 사진 v6.5) ----------
-- 버킷 sail41 (공개 읽기, 파일당 100MB 설정. 단 Supabase 무료 요금제는 프로젝트 전체 상한이 파일당 50MB 라 그 이상은 거부됨 → 화면이 50MB 넘는 파일을 45MB 조각으로 나눠 올림, v6.22). 업로드는 anon 키로 chat/·items/ 경로에만.
-- 허용 형식(v6.22: 사진·동영상·소리 전체, 문서·압축). 화면은 목록에 없는 형식을 application/octet-stream 으로 올리므로 형식 때문에 실패하지 않는다.
-- 로컬 PostgreSQL 에는 storage 스키마가 없으므로 있을 때만 실행한다.
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('sail41', 'sail41', true, 104857600,
      array['image/*','video/*','audio/*','application/pdf','text/plain','text/csv','text/markdown','application/json','application/rtf',
            'application/zip','application/x-zip-compressed','application/vnd.rar','application/x-rar-compressed','application/x-7z-compressed',
            'application/x-hwp','application/haansofthwp','application/vnd.hancom.hwp','application/vnd.hancom.hwpx','application/x-hwpx',
            'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-word.document.macroEnabled.12',
            'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-excel.sheet.macroEnabled.12',
            'application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','application/vnd.openxmlformats-officedocument.presentationml.slideshow','application/vnd.ms-powerpoint.presentation.macroEnabled.12','application/octet-stream'])
    on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
    execute 'drop policy if exists "sail41 chat upload" on storage.objects';
    -- 경로는 chat/<톡방id>/<난수>.<확장자> (41망) 또는 items/<schedule|tasks|personal|briefing>/<난수>.<확장자> (일정·업무 사진 v6.5, 브리핑 공유 이미지 v6.20) 세 단계만
    -- (화면 chatUpload · itemUpload 의 key 형식과 같아야 함). 수정 정책은 없고, 삭제는 편집 PIN 으로 승인된 파일만(아래 0mile 연동의 정리 기능) 가능하다
    execute $p$create policy "sail41 chat upload" on storage.objects for insert to anon, authenticated
      with check (bucket_id = 'sail41' and ((storage.foldername(name))[1] = 'chat' or (storage.foldername(name))[1] = 'items')
        and name ~ '^(chat/[A-Za-z0-9_.%-]{1,64}|items/(schedule|tasks|personal|briefing))/[A-Za-z0-9_.-]{1,80}$')$p$;   -- briefing: 카카오톡 공유용 브리핑 이미지
    execute 'drop policy if exists "sail41 public read" on storage.objects';
    execute $p$create policy "sail41 public read" on storage.objects for select to anon, authenticated using (bucket_id = 'sail41')$p$;
  end if;
end $$;

-- ---------- 0mile 연동 (v6.26): 메모 맞추기 · 저장소 사용량 · 오래된 첨부 정리 ----------
-- 0mile(공마일) 화면만 부른다. SAIL:41 화면·로컬 서버는 쓰지 않는다.
-- (1) 메모: 개인업무와 같은 본인 확인(번호 + 비밀번호). 사람마다 따로 보관, 한 사람 3,000개까지
create table if not exists public.ictc_zm (
  uid         text not null,
  id          text not null,
  data        jsonb not null,
  updated_at  timestamptz not null default now(),
  primary key (uid, id)
);
alter table public.ictc_zm enable row level security;
revoke all on public.ictc_zm from anon, authenticated;

create or replace function public.ictc_zm_list(p_id text, p_pin text)
returns table (data jsonb, updated_at timestamptz) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_user_check(p_id, p_pin);
  return query select z.data, z.updated_at from public.ictc_zm z where z.uid = p_id;
end $$;

create or replace function public.ictc_zm_save(p_id text, p_pin text, p_items jsonb)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare it jsonb; n int := 0;
begin
  perform public.ictc_user_check(p_id, p_pin);
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 300 then raise exception 'ITEM_TOO_LARGE'; end if;
  for it in select * from jsonb_array_elements(p_items) loop
    perform public.ictc_check_item(it);
    insert into public.ictc_zm (uid, id, data, updated_at) values (p_id, it->>'id', it, now())
    on conflict (uid, id) do update set data = excluded.data, updated_at = now();
    n := n + 1;
  end loop;
  -- 지움 표시는 90일 뒤 정리(그동안 다른 기기가 지움을 받아 간다)
  delete from public.ictc_zm where uid = p_id and data->'deleted' = 'true'::jsonb and updated_at < now() - interval '90 days';
  if (select count(*) from public.ictc_zm where uid = p_id) > 3000 then raise exception 'ITEM_TOO_LARGE'; end if;
  return n;
end $$;

-- (2) 사용량: DB 크기와 첨부 저장소(sail41 버킷) 크기. 로컬 PostgreSQL 처럼 storage 가 없으면 저장소 값은 null
--     orphan = 어느 글·일정에서도 쓰지 않는 첨부(41망은 톡방마다 최근 300개 글만 남기므로 밀려난 글의 첨부가 남는다). 올린 지 30일 지난 것만 센다
create or replace function public.ictc_usage(p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare r jsonb := jsonb_build_object('db', pg_database_size(current_database())); s jsonb;
begin
  perform public.ictc_require_view(p_pin);
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    execute $q$
      with o as (select name, created_at, coalesce((metadata->>'size')::bigint, 0) as sz from storage.objects where bucket_id = 'sail41'),
           x as (select o.*, public.ictc_file_used(o.name) as used from o)
      select jsonb_build_object(
        'st', coalesce(sum(sz), 0), 'n', count(*),
        'orphan', coalesce(sum(sz) filter (where not used and created_at < now() - interval '30 days'), 0),
        'orphan_n', count(*) filter (where not used and created_at < now() - interval '30 days'),
        'old', coalesce(sum(sz) filter (where used and name like 'chat/%' and created_at < now() - interval '180 days'), 0),
        'old_n', count(*) filter (where used and name like 'chat/%' and created_at < now() - interval '180 days')) from x $q$ into s;
    r := r || s;
  end if;
  return r;
end $$;

-- 내부 전용: 이 첨부를 쓰는 글·일정·업무(휴지통 30일 포함)가 있는가
create or replace function public.ictc_file_used(p_name text)
returns boolean language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from public.ictc_items i where strpos(i.data::text, p_name) > 0)
      or exists (select 1 from public.ictc_items_deleted d where strpos(d.data::text, p_name) > 0);
$$;

-- (3) 정리: 편집 PIN 을 아는 사람이 ictc_purge_plan 으로 지울 파일을 승인하면, 승인된 이름만 10분 동안 저장소 API 로 지울 수 있다.
--     (공개 anon 키만으로는 아무것도 못 지운다. storage.objects 를 SQL 로 직접 지우면 실제 파일이 남으므로 저장소 API 를 거친다)
create table if not exists public.ictc_purge (name text primary key, sz bigint not null default 0, used boolean not null default false, until timestamptz not null);
alter table public.ictc_purge enable row level security;
revoke all on public.ictc_purge from anon, authenticated;

-- p_old_days = 0: 쓰지 않는 첨부만. 90 이상: 그 날수보다 오래된 41망 첨부도(글에서는 첨부만 빠진다)
create or replace function public.ictc_purge_plan(p_edit_pin text, p_old_days int default 0)
returns table (name text, sz bigint, used boolean) language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public.ictc_require_edit(p_edit_pin);
  if coalesce(p_old_days, 0) <> 0 and p_old_days < 90 then raise exception 'PURGE_DAYS_TOO_SHORT'; end if;
  delete from public.ictc_purge;
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    execute $q$
      insert into public.ictc_purge (name, sz, used, until)
      select x.name, x.sz, x.used, now() + interval '10 minutes' from (
        select o.name, o.created_at, coalesce((o.metadata->>'size')::bigint, 0) as sz, public.ictc_file_used(o.name) as used
          from storage.objects o where o.bucket_id = 'sail41') x
       where (not x.used and x.created_at < now() - interval '30 days')
          or ($1 >= 90 and x.used and x.name like 'chat/%' and x.created_at < now() - make_interval(days => $1))
       order by x.created_at limit 2000 $q$ using coalesce(p_old_days, 0);
  end if;
  return query select g.name, g.sz, g.used from public.ictc_purge g order by g.name;
end $$;

-- 저장소 삭제 정책이 부르는 확인 함수(예/아니오만 돌려준다)
create or replace function public.ictc_purge_allowed(p_name text)
returns boolean language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from public.ictc_purge g where g.name = p_name and g.until > now());
$$;

-- 지운 뒤 마무리: 실제로 사라진 첨부를 41망 글에서 빼고(글만 남으면 그대로, 첨부뿐이던 글은 '(정리된 첨부)'), 승인 목록을 비운다. 돌려주는 값 = 지워진 파일 수
create or replace function public.ictc_purge_done(p_edit_pin text)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare g record; n int := 0; gone boolean;
begin
  perform public.ictc_require_edit(p_edit_pin);
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    for g in select * from public.ictc_purge loop
      execute 'select not exists (select 1 from storage.objects where bucket_id = ''sail41'' and name = $1)' into gone using g.name;
      if not gone then continue; end if;
      n := n + 1;
      if g.used then
        update public.ictc_items i set data = jsonb_set(i.data, '{files}', coalesce((select jsonb_agg(f) from jsonb_array_elements(i.data->'files') f where strpos(f::text, g.name) = 0), '[]'::jsonb))
         where i.kind = 'chat' and jsonb_typeof(i.data->'files') = 'array' and i.data->'files' <> '[]'::jsonb and strpos((i.data->'files')::text, g.name) > 0;
      end if;
    end loop;
    update public.ictc_items i set data = jsonb_set(i.data, '{text}', to_jsonb('(정리된 첨부)'::text))
     where i.kind = 'chat' and i.data->'files' = '[]'::jsonb and coalesce(i.data->>'text', '') = '' and coalesce(i.data->'deleted', 'false'::jsonb) <> 'true'::jsonb;
  end if;
  delete from public.ictc_purge;
  return n;
end $$;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    execute 'drop policy if exists "sail41 purge approved" on storage.objects';
    execute $p$create policy "sail41 purge approved" on storage.objects for delete to anon, authenticated
      using (bucket_id = 'sail41' and public.ictc_purge_allowed(name))$p$;
  end if;
end $$;

-- ---------- 권한 ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'ictc\_%' loop
    execute format('revoke all on function %s from public', f.sig);
    if f.name in ('ictc_fail_delay', 'ictc_check_pin', 'ictc_check_view_pin', 'ictc_user_check', 'ictc_require_view', 'ictc_require_edit', 'ictc_trash', 'ictc_chat_check', 'ictc_check_item', 'ictc_dt', 'ictc_briefing_text', 'ictc_chat_briefing', 'ictc_news_set', 'ictc_news_rank', 'ictc_news_fetch', 'ictc_news_pick', 'ictc_urlencode', 'ictc_push_kick', 'ictc_file_used', 'ictc_kakao_kv', 'ictc_kakao_put', 'ictc_kakao_pick_token', 'ictc_kakao_refresh', 'ictc_kakao_send') then
      execute format('revoke all on function %s from anon, authenticated', f.sig);   -- 내부 전용
    else
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    end if;
  end loop;
end $$;
