-- Electrical Engineering Study Hub: PostgreSQL / Supabase starter schema
-- Apply in Supabase SQL Editor. Configure RLS policies and storage policies before production.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  role text not null default 'student' check (role in ('student','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  slug text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.materials (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  subject_id uuid references public.subjects(id),
  semester int check (semester between 1 and 8),
  university text,
  exam_year int,
  material_type text not null check (material_type in ('previous_year','important_questions','model_paper','solved_paper','notes')),
  access_level text not null default 'PREMIUM' check (access_level in ('FREE','PREMIUM')),
  storage_path text not null,
  preview_path text,
  is_published boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  duration_days int not null check (duration_days > 0),
  price_npr numeric(10,2) not null check (price_npr >= 0),
  is_active boolean not null default true
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  plan_id uuid not null references public.plans(id),
  gateway text not null check (gateway in ('esewa','khalti','other')),
  gateway_reference text unique,
  amount_npr numeric(10,2) not null,
  status text not null default 'pending' check (status in ('pending','verified','failed','refunded')),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  plan_id uuid not null references public.plans(id),
  payment_id uuid not null unique references public.payments(id),
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null default 'active' check (status in ('active','expired','cancelled')),
  created_at timestamptz not null default now()
);

create table if not exists public.downloads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  material_id uuid not null references public.materials(id),
  downloaded_at timestamptz not null default now()
);

create index if not exists materials_filter_idx on public.materials(subject_id, semester, university, exam_year, access_level);
create index if not exists subscriptions_user_expiry_idx on public.subscriptions(user_id, expires_at desc);
create index if not exists payments_user_created_idx on public.payments(user_id, created_at desc);

-- Helper: active membership. Always enforce access on the server, never trust client state.
create or replace function public.has_active_subscription(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.subscriptions s
    where s.user_id = p_user and s.status = 'active'
      and s.starts_at <= now() and s.expires_at > now()
  );
$$;

-- Example policy pattern: authenticated users may read published free materials.
alter table public.materials enable row level security;
create policy "published free materials readable" on public.materials
for select to anon, authenticated
using (is_published = true and access_level = 'FREE');

-- Premium materials should be selected through a SECURITY DEFINER RPC or trusted server route
-- that checks auth.uid() and has_active_subscription(auth.uid()). Do not add a public SELECT policy.
-- Store PDFs in a PRIVATE bucket. Generate short-lived signed URLs only after server-side checks.
-- Admin role must be verified server-side from profiles; never allow users to self-assign role=admin.

insert into public.plans(name,duration_days,price_npr)
values ('1 Month',30,199),('3 Months',90,499),('6 Months',180,899),('12 Months',365,1499)
on conflict do nothing;
