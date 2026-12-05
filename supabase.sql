-- =====================================================================
--  Igreja Geração Livre (IGL) · Sistema da Igreja — banco de dados (Supabase)
--  Rode este arquivo inteiro uma vez no SQL Editor do projeto.
--  Pode rodar de novo sem perder dados (usa IF NOT EXISTS / OR REPLACE).
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- TABELAS
-- ---------------------------------------------------------------------
create table if not exists public.ministerios (
  id        uuid primary key default gen_random_uuid(),
  nome      text not null,
  modulo    text unique,                 -- 'cantina' libera o módulo Cantina
  criado_em timestamptz not null default now()
);

create table if not exists public.membros (
  id        uuid primary key references auth.users(id) on delete cascade,
  nome      text not null,
  usuario   text not null unique,
  telefone  text not null default '',
  master    boolean not null default false,
  ativo     boolean not null default true,
  criado_em timestamptz not null default now()
);

-- ficha cadastral (v2): status de aprovação e dados pessoais
alter table public.membros alter column usuario drop not null;
alter table public.membros add column if not exists status text not null default 'ativo';
alter table public.membros drop constraint if exists membros_status_check;
alter table public.membros add constraint membros_status_check check (status in ('pendente','ativo','inativo'));
alter table public.membros add column if not exists email         text not null default '';
alter table public.membros add column if not exists nascimento    date;
alter table public.membros add column if not exists sexo          text not null default '';
alter table public.membros add column if not exists estado_civil  text not null default '';
alter table public.membros add column if not exists cpf           text not null default '';
alter table public.membros add column if not exists cep           text not null default '';
alter table public.membros add column if not exists endereco      text not null default '';
alter table public.membros add column if not exists numero        text not null default '';
alter table public.membros add column if not exists complemento   text not null default '';
alter table public.membros add column if not exists bairro        text not null default '';
alter table public.membros add column if not exists cidade        text not null default '';
alter table public.membros add column if not exists uf            text not null default '';
alter table public.membros add column if not exists batizado      boolean;
alter table public.membros add column if not exists data_batismo  date;
alter table public.membros add column if not exists membro_desde  date;
alter table public.membros add column if not exists profissao     text not null default '';
alter table public.membros add column if not exists observacoes   text not null default '';
alter table public.membros add column if not exists aceite_em     timestamptz;
alter table public.membros add column if not exists atualizado_em timestamptz;

-- a coluna "ativo" acompanha o status
create or replace function public.trg_membro_status() returns trigger
language plpgsql as $$ begin new.ativo := (new.status = 'ativo'); return new; end $$;
drop trigger if exists membro_status on public.membros;
create trigger membro_status before insert or update on public.membros for each row execute function public.trg_membro_status();

create table if not exists public.membro_ministerios (
  membro_id     uuid not null references public.membros(id) on delete cascade,
  ministerio_id uuid not null references public.ministerios(id) on delete cascade,
  papel         text not null default 'vendedor' check (papel in ('vendedor','coordenador')),
  primary key (membro_id, ministerio_id)
);

create table if not exists public.produtos (
  id        uuid primary key default gen_random_uuid(),
  nome      text not null unique,
  tipo      text not null default 'produzido' check (tipo in ('produzido','revenda')),
  categoria text not null default 'Outros',
  unidade   text not null default 'un',
  custo     numeric(12,4) not null default 0,
  preco     numeric(12,2) not null default 0,
  estoque   numeric(12,3) not null default 0,
  minimo    numeric(12,3) not null default 0,
  ativo     boolean not null default true,
  criado_em timestamptz not null default now()
);

create table if not exists public.caixas (
  id               uuid primary key default gen_random_uuid(),
  evento           text not null,
  data             date not null default (now() at time zone 'America/Cuiaba')::date,
  troco_inicial    numeric(12,2) not null default 0,
  status           text not null default 'aberto' check (status in ('aberto','fechado')),
  aberto_por       uuid references public.membros(id) default auth.uid(),
  aberto_em        timestamptz not null default now(),
  dinheiro_contado numeric(12,2),
  diferenca        numeric(12,2),
  obs              text not null default '',
  fechado_por      uuid references public.membros(id),
  fechado_em       timestamptz
);
-- só pode existir um caixa aberto por vez
create unique index if not exists caixas_um_aberto on public.caixas ((status)) where status = 'aberto';

create table if not exists public.vendas (
  id        uuid primary key,              -- gerado no aparelho (permite venda offline sem duplicar)
  data      date not null,
  forma     text not null,
  itens     jsonb not null,                -- [{produtoId, nome, qtd, preco, custo}]
  total     numeric(12,2) not null,
  obs       text not null default '',
  caixa_id  uuid references public.caixas(id),
  membro_id uuid references public.membros(id) default auth.uid(),
  criado_em timestamptz not null default now()
);
create index if not exists vendas_data on public.vendas(data);
create index if not exists vendas_caixa on public.vendas(caixa_id);

create table if not exists public.despesas (
  id         uuid primary key default gen_random_uuid(),
  data       date not null,
  categoria  text not null,
  descricao  text not null default '',
  valor      numeric(12,2) not null check (valor > 0),
  forma      text not null,
  produto_id uuid references public.produtos(id),
  qtd        numeric(12,3) not null default 0,
  membro_id  uuid references public.membros(id) default auth.uid(),
  criado_em  timestamptz not null default now()
);
create index if not exists despesas_data on public.despesas(data);

create table if not exists public.movimentos (
  id         uuid primary key default gen_random_uuid(),
  data       date not null default (now() at time zone 'America/Cuiaba')::date,
  produto_id uuid references public.produtos(id) on delete cascade,
  tipo       text not null,
  qtd        numeric(12,3) not null,
  obs        text not null default '',
  membro_id  uuid references public.membros(id),
  criado_em  timestamptz not null default now()
);

create table if not exists public.exclusoes (
  id        uuid primary key default gen_random_uuid(),
  tabela    text not null,
  registro  jsonb not null,
  motivo    text not null,
  membro_id uuid references public.membros(id) default auth.uid(),
  criado_em timestamptz not null default now()
);

-- acesso pela API (as linhas continuam protegidas pelas regras RLS abaixo)
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;

-- ---------------------------------------------------------------------
-- FUNÇÕES DE PERMISSÃO
-- ---------------------------------------------------------------------
create or replace function public.membro_ativo() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros where id = auth.uid() and status = 'ativo');
$$;

create or replace function public.eh_master() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros where id = auth.uid() and status = 'ativo' and master);
$$;

create or replace function public.papel_cantina() returns text
language sql stable security definer set search_path = public as $$
  select mm.papel
    from membro_ministerios mm
    join ministerios mi on mi.id = mm.ministerio_id and mi.modulo = 'cantina'
    join membros m on m.id = mm.membro_id and m.status = 'ativo'
   where mm.membro_id = auth.uid()
   limit 1;
$$;

create or replace function public.na_cantina() returns boolean
language sql stable security definer set search_path = public as $$ select public.papel_cantina() is not null; $$;

create or replace function public.coord_cantina() returns boolean
language sql stable security definer set search_path = public as $$ select public.papel_cantina() = 'coordenador'; $$;

-- ---------------------------------------------------------------------
-- SEGURANÇA (RLS)
-- ---------------------------------------------------------------------
alter table public.ministerios        enable row level security;
alter table public.membros            enable row level security;
alter table public.membro_ministerios enable row level security;
alter table public.produtos           enable row level security;
alter table public.caixas             enable row level security;
alter table public.vendas             enable row level security;
alter table public.despesas           enable row level security;
alter table public.movimentos         enable row level security;
alter table public.exclusoes          enable row level security;

do $$
declare r record;
begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public'
    and tablename in ('ministerios','membros','membro_ministerios','produtos','caixas','vendas','despesas','movimentos','exclusoes')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- ministérios e membros: todo membro ativo lê; só master altera
create policy min_sel on public.ministerios for select using (membro_ativo());
create policy min_ins on public.ministerios for insert with check (eh_master());
create policy min_upd on public.ministerios for update using (eh_master());
create policy min_del on public.ministerios for delete using (eh_master() and modulo is null);

-- fichas: cada um vê a própria; o master vê todas (nomes para os demais vêm de nomes_membros)
create policy mem_sel on public.membros for select using (id = auth.uid() or eh_master());
create policy mem_ins on public.membros for insert with check (eh_master());
create policy mem_upd on public.membros for update using (eh_master());

create policy mm_sel on public.membro_ministerios for select using (membro_ativo());
create policy mm_ins on public.membro_ministerios for insert with check (eh_master());
create policy mm_upd on public.membro_ministerios for update using (eh_master());
create policy mm_del on public.membro_ministerios for delete using (eh_master());

-- produtos: cantina lê; coordenador cadastra e edita
create policy prod_sel on public.produtos for select using (na_cantina());
create policy prod_ins on public.produtos for insert with check (coord_cantina());
create policy prod_upd on public.produtos for update using (coord_cantina());

-- caixas: qualquer integrante da cantina abre, vê e fecha
create policy cx_sel on public.caixas for select using (na_cantina());
create policy cx_ins on public.caixas for insert with check (na_cantina());
create policy cx_upd on public.caixas for update using (na_cantina());

-- vendas: coordenador vê tudo; vendedor vê as próprias e as do caixa aberto
create policy ven_sel on public.vendas for select using (
  coord_cantina()
  or (na_cantina() and (membro_id = auth.uid() or caixa_id in (select id from public.caixas where status = 'aberto')))
);
create policy ven_ins on public.vendas for insert with check (na_cantina() and membro_id = auth.uid());
-- exclusão de venda/despesa só pela função excluir_lancamento (com motivo)

-- despesas, movimentos e exclusões: só coordenador (e master nas exclusões)
create policy des_sel on public.despesas for select using (coord_cantina());
create policy des_ins on public.despesas for insert with check (coord_cantina() and membro_id = auth.uid());
create policy mov_sel on public.movimentos for select using (coord_cantina());
create policy exc_sel on public.exclusoes for select using (coord_cantina() or eh_master());

-- ---------------------------------------------------------------------
-- ESTOQUE AUTOMÁTICO
-- ---------------------------------------------------------------------
-- venda: baixa o estoque dos itens de revenda
create or replace function public.trg_venda_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
declare i jsonb; p public.produtos;
begin
  for i in select * from jsonb_array_elements(new.itens) loop
    select * into p from produtos where id = (i->>'produtoId')::uuid for update;
    if found and p.tipo = 'revenda' then
      update produtos set estoque = estoque - (i->>'qtd')::numeric where id = p.id;
      insert into movimentos (data, produto_id, tipo, qtd, membro_id)
      values (new.data, p.id, 'venda', -(i->>'qtd')::numeric, new.membro_id);
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists venda_estoque on public.vendas;
create trigger venda_estoque after insert on public.vendas for each row execute function public.trg_venda_estoque();

-- despesa de compra de revenda: dá entrada no estoque e atualiza o custo médio
create or replace function public.trg_despesa_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.produto_id is not null and new.qtd > 0 then
    update produtos
       set custo = case when estoque > 0 then (estoque * custo + new.valor) / (estoque + new.qtd) else new.valor / new.qtd end,
           estoque = estoque + new.qtd
     where id = new.produto_id and tipo = 'revenda';
    insert into movimentos (data, produto_id, tipo, qtd, obs, membro_id)
    values (new.data, new.produto_id, 'compra', new.qtd, 'R$ ' || to_char(new.valor / new.qtd, 'FM999G990D00') || ' por unidade', new.membro_id);
  end if;
  return new;
end $$;
drop trigger if exists despesa_estoque on public.despesas;
create trigger despesa_estoque after insert on public.despesas for each row execute function public.trg_despesa_estoque();

-- ---------------------------------------------------------------------
-- FUNÇÕES CHAMADAS PELO APP
-- ---------------------------------------------------------------------
-- excluir venda ou despesa: só coordenador, com motivo, desfaz o estoque e registra
create or replace function public.excluir_lancamento(p_tipo text, p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare r jsonb; i jsonb; p public.produtos;
begin
  if not coord_cantina() then raise exception 'Somente coordenadores da cantina podem excluir lançamentos.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Informe o motivo da exclusão.'; end if;
  if p_tipo = 'venda' then
    select to_jsonb(v) into r from vendas v where v.id = p_id;
    if r is null then raise exception 'Venda não encontrada.'; end if;
    for i in select * from jsonb_array_elements(r->'itens') loop
      select * into p from produtos where id = (i->>'produtoId')::uuid for update;
      if found and p.tipo = 'revenda' then
        update produtos set estoque = estoque + (i->>'qtd')::numeric where id = p.id;
        insert into movimentos (produto_id, tipo, qtd, obs, membro_id) values (p.id, 'estorno de venda', (i->>'qtd')::numeric, p_motivo, auth.uid());
      end if;
    end loop;
    delete from vendas where id = p_id;
  elsif p_tipo = 'despesa' then
    select to_jsonb(d) into r from despesas d where d.id = p_id;
    if r is null then raise exception 'Despesa não encontrada.'; end if;
    if r->>'produto_id' is not null and (r->>'qtd')::numeric > 0 then
      update produtos set estoque = estoque - (r->>'qtd')::numeric where id = (r->>'produto_id')::uuid;
      insert into movimentos (produto_id, tipo, qtd, obs, membro_id) values ((r->>'produto_id')::uuid, 'estorno de compra', -(r->>'qtd')::numeric, p_motivo, auth.uid());
    end if;
    delete from despesas where id = p_id;
  else
    raise exception 'Tipo inválido.';
  end if;
  insert into exclusoes (tabela, registro, motivo, membro_id) values (p_tipo, r, trim(p_motivo), auth.uid());
end $$;

-- ajuste manual de estoque (doação, perda, consumo interno, inventário)
create or replace function public.ajustar_estoque(p_produto uuid, p_tipo text, p_qtd numeric, p_obs text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.produtos; delta numeric;
begin
  if not coord_cantina() then raise exception 'Somente coordenadores ajustam o estoque.'; end if;
  select * into p from produtos where id = p_produto for update;
  if not found or p.tipo <> 'revenda' then raise exception 'Item sem controle de estoque.'; end if;
  if p_qtd < 0 then raise exception 'Quantidade inválida.'; end if;
  delta := case p_tipo when 'entrada' then p_qtd when 'inventario' then p_qtd - p.estoque when 'perda' then -p_qtd when 'saida' then -p_qtd end;
  if delta is null then raise exception 'Tipo de ajuste inválido.'; end if;
  if p_tipo = 'entrada' and p_qtd > 0 and p.estoque > 0 then
    update produtos set custo = (estoque * custo) / (estoque + p_qtd) where id = p.id;   -- doação dilui o custo médio
  end if;
  update produtos set estoque = estoque + delta where id = p.id;
  insert into movimentos (produto_id, tipo, qtd, obs, membro_id) values (p.id, p_tipo, delta, coalesce(p_obs, ''), auth.uid());
end $$;

-- primeiro acesso: o sistema está vazio?
create or replace function public.sistema_vazio() returns boolean
language sql stable security definer set search_path = public as $$ select not exists (select 1 from membros); $$;

-- primeiro acesso: quem acabou de se cadastrar vira o master inicial (só funciona com o sistema vazio)
create or replace function public.criar_primeiro_master(p_nome text, p_usuario text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
  if exists (select 1 from membros) then raise exception 'O sistema já tem administrador.'; end if;
  insert into membros (id, nome, usuario, master, ativo) values (auth.uid(), p_nome, lower(p_usuario), true, true);
  insert into membro_ministerios (membro_id, ministerio_id, papel)
  select auth.uid(), id, 'coordenador' from ministerios where modulo = 'cantina';
end $$;

-- o próprio membro preenche ou atualiza a ficha; o primeiro cadastro do sistema vira master
create or replace function public.salvar_minha_ficha(d jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare primeiro boolean; v_email text; v_usuario text; faltando text;
begin
  if auth.uid() is null then raise exception 'Sessão inválida.'; end if;
  select string_agg(c, ', ') into faltando from unnest(array['nome','nascimento','sexo','telefone','cep','endereco','numero','bairro','cidade','uf']) c
   where coalesce(trim(d->>c), '') = '';
  if faltando is not null then raise exception 'Preencha: %', faltando; end if;
  if coalesce((d->>'aceite')::boolean, false) is not true then raise exception 'É preciso aceitar o uso dos dados.'; end if;
  primeiro := not exists (select 1 from membros);
  select email into v_email from auth.users where id = auth.uid();
  v_usuario := lower(nullif(trim(d->>'usuario'), ''));
  if v_usuario is not null and v_email is distinct from v_usuario || '@amoracasa-igl.app' then v_usuario := null; end if;
  insert into membros (id, nome, usuario, email, telefone, nascimento, sexo, estado_civil, cpf, cep, endereco, numero, complemento, bairro, cidade, uf,
                       batizado, data_batismo, membro_desde, profissao, observacoes, master, status, aceite_em, atualizado_em)
  values (auth.uid(), trim(d->>'nome'), v_usuario, coalesce(d->>'email', ''), d->>'telefone', (d->>'nascimento')::date, d->>'sexo', coalesce(d->>'estado_civil', ''),
          coalesce(d->>'cpf', ''), d->>'cep', d->>'endereco', d->>'numero', coalesce(d->>'complemento', ''), d->>'bairro', d->>'cidade', upper(d->>'uf'),
          (d->>'batizado')::boolean, nullif(d->>'data_batismo', '')::date, nullif(d->>'membro_desde', '')::date, coalesce(d->>'profissao', ''), coalesce(d->>'observacoes', ''),
          primeiro, case when primeiro then 'ativo' else 'pendente' end, now(), now())
  on conflict (id) do update set
    nome = excluded.nome, email = excluded.email, telefone = excluded.telefone, nascimento = excluded.nascimento, sexo = excluded.sexo,
    estado_civil = excluded.estado_civil, cpf = excluded.cpf, cep = excluded.cep, endereco = excluded.endereco, numero = excluded.numero,
    complemento = excluded.complemento, bairro = excluded.bairro, cidade = excluded.cidade, uf = excluded.uf, batizado = excluded.batizado,
    data_batismo = excluded.data_batismo, membro_desde = excluded.membro_desde, profissao = excluded.profissao, observacoes = excluded.observacoes,
    aceite_em = coalesce(membros.aceite_em, now()), atualizado_em = now();
  if primeiro then
    insert into membro_ministerios (membro_id, ministerio_id, papel)
    select auth.uid(), id, 'coordenador' from ministerios where modulo = 'cantina' on conflict do nothing;
  end if;
  return (select status from membros where id = auth.uid());
end $$;

-- nomes de todos (sem dados pessoais) para quem é membro ativo
create or replace function public.nomes_membros() returns table (id uuid, nome text)
language sql stable security definer set search_path = public as $$
  select m.id, m.nome from membros m where membro_ativo();
$$;

-- master redefine a senha de um membro
create or replace function public.redefinir_senha(p_membro uuid, p_senha text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not eh_master() then raise exception 'Somente usuários master redefinem senhas.'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa de ao menos 6 caracteres.'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_senha, extensions.gen_salt('bf')), updated_at = now() where id = p_membro;
end $$;

revoke execute on function public.excluir_lancamento(text, uuid, text) from anon;
revoke execute on function public.ajustar_estoque(uuid, text, numeric, text) from anon;
revoke execute on function public.criar_primeiro_master(text, text) from anon;
revoke execute on function public.redefinir_senha(uuid, text) from anon;
revoke execute on function public.salvar_minha_ficha(jsonb) from anon;
revoke execute on function public.nomes_membros() from anon;
grant execute on function public.sistema_vazio() to anon, authenticated;

-- ---------------------------------------------------------------------
-- DADOS INICIAIS
-- ---------------------------------------------------------------------
insert into public.ministerios (nome, modulo)
select 'Cantina', 'cantina' where not exists (select 1 from public.ministerios where modulo = 'cantina');
insert into public.ministerios (nome)
select n from unnest(array['Louvor','Recepção','Mídia','Infantil','Diaconia']) n
where not exists (select 1 from public.ministerios m where m.nome = n);

-- =====================================================================
--  IGL · migração v3 — reforço de segurança
--  Pode rodar mais de uma vez.
-- =====================================================================

-- 1) Funções: nada para quem não fez login (anon herdava de PUBLIC)
do $$
declare f text;
begin
  foreach f in array array[
    'public.excluir_lancamento(text, uuid, text)',
    'public.ajustar_estoque(uuid, text, numeric, text)',
    'public.criar_primeiro_master(text, text)',
    'public.redefinir_senha(uuid, text)',
    'public.salvar_minha_ficha(jsonb)',
    'public.nomes_membros()',
    'public.membro_ativo()', 'public.eh_master()', 'public.papel_cantina()', 'public.na_cantina()', 'public.coord_cantina()'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
-- funções de gatilho não são chamáveis por ninguém pela API
revoke execute on function public.trg_venda_estoque()   from public, anon, authenticated;
revoke execute on function public.trg_despesa_estoque() from public, anon, authenticated;
revoke execute on function public.trg_membro_status()   from public, anon, authenticated;
-- quem não fez login não mexe em nenhuma tabela
revoke all on all tables in schema public from anon;

-- 2) Caixa: vendedor só mexe no caixa ABERTO; caixa fechado só o coordenador altera
drop policy if exists cx_upd on public.caixas;
create policy cx_upd on public.caixas for update
  using (coord_cantina() or (na_cantina() and status = 'aberto'))
  with check (coord_cantina() or na_cantina());

-- 3) Vendas: valores coerentes e só em caixa aberto
--    (venda feita sem internet pode chegar até 12 h depois do fechamento)
alter table public.vendas drop constraint if exists vendas_total_ok;
alter table public.vendas add constraint vendas_total_ok check (total >= 0) not valid;

create or replace function public.trg_venda_valida() returns trigger
language plpgsql security definer set search_path = public as $$
declare i jsonb; cx public.caixas;
begin
  if jsonb_typeof(new.itens) <> 'array' or jsonb_array_length(new.itens) = 0 then raise exception 'Venda sem itens.'; end if;
  for i in select * from jsonb_array_elements(new.itens) loop
    if coalesce((i->>'qtd')::numeric, 0) <= 0 then raise exception 'Quantidade inválida na venda.'; end if;
    if coalesce((i->>'preco')::numeric, -1) < 0 then raise exception 'Preço inválido na venda.'; end if;
  end loop;
  if new.caixa_id is not null then
    select * into cx from caixas where id = new.caixa_id;
    if not found then raise exception 'Caixa não encontrado.'; end if;
    if cx.status = 'fechado' and cx.fechado_em < now() - interval '12 hours' then
      raise exception 'Este caixa já foi fechado.';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.trg_venda_valida() from public, anon, authenticated;
drop trigger if exists venda_valida on public.vendas;
create trigger venda_valida before insert on public.vendas for each row execute function public.trg_venda_valida();

-- 4) Redefinir senha: só de membros cadastrados; senha de outro master não
create or replace function public.redefinir_senha(p_membro uuid, p_senha text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not eh_master() then raise exception 'Somente usuários master redefinem senhas.'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa de ao menos 6 caracteres.'; end if;
  if not exists (select 1 from membros where id = p_membro) then raise exception 'Membro não encontrado.'; end if;
  if p_membro <> auth.uid() and exists (select 1 from membros where id = p_membro and master) then
    raise exception 'A senha de outro master só pode ser trocada por ele mesmo.';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_senha, extensions.gen_salt('bf')), updated_at = now() where id = p_membro;
end $$;
revoke execute on function public.redefinir_senha(uuid, text) from public, anon;
grant execute on function public.redefinir_senha(uuid, text) to authenticated;

-- 5) Fichas: o master não consegue tirar o próprio acesso de master por engano
--    nem deixar o sistema sem nenhum master ativo
create or replace function public.trg_membro_master_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (old.master and old.status = 'ativo') and not (new.master and new.status = 'ativo')
     and not exists (select 1 from membros where id <> old.id and master and status = 'ativo') then
    raise exception 'O sistema precisa de ao menos um master ativo.';
  end if;
  return new;
end $$;
revoke execute on function public.trg_membro_master_guard() from public, anon, authenticated;
drop trigger if exists membro_master_guard on public.membros;
create trigger membro_master_guard before update on public.membros for each row execute function public.trg_membro_master_guard();

-- =====================================================================
--  IGL · migração v4 — confirmação de e-mail
--  Logins por usuário criados pelo master não têm e-mail real:
--  nascem já confirmados, sem envio de e-mail.
-- =====================================================================
create or replace function public.criar_login(p_usuario text, p_senha text) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid := gen_random_uuid(); v_email text;
begin
  if not eh_master() then raise exception 'Somente usuários master criam logins.'; end if;
  p_usuario := lower(trim(coalesce(p_usuario, '')));
  if p_usuario !~ '^[a-z0-9._-]{3,}$' then raise exception 'Usuário: mínimo 3 caracteres, só letras, números, ponto, hífen ou sublinhado.'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa de ao menos 6 caracteres.'; end if;
  v_email := p_usuario || '@amoracasa-igl.app';
  if exists (select 1 from auth.users where lower(email) = v_email) then raise exception 'Este usuário já existe.'; end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change, email_change_token_current, phone_change, phone_change_token, reauthentication_token)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
          extensions.crypt(p_senha, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now(),
          '', '', '', '', '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (v_id::text, v_id, jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true), 'email', now(), now(), now());
  return v_id;
end $$;
revoke execute on function public.criar_login(text, text) from public, anon;
grant execute on function public.criar_login(text, text) to authenticated;
