
-- =====================================================================
--  IGL · migração v5 — notificações, push, aniversariantes,
--  auditoria e backups automáticos. Pode rodar mais de uma vez.
-- =====================================================================

-- ---------- utilidades ----------
create or replace function public.brl(v numeric) returns text language sql immutable as $$
  select 'R$ ' || translate(to_char(coalesce(v,0), 'FM999G999G990D00'), ',.', '.,') $$;
create or replace function public.qtd_txt(v numeric) returns text language sql immutable as $$
  select case when v = trunc(v) then trunc(v)::bigint::text else rtrim(v::text, '0') end $$;

-- ---------- NOTIFICAÇÕES ----------
create table if not exists public.notificacoes (
  id           uuid primary key default gen_random_uuid(),
  membro_id    uuid not null references public.membros(id) on delete cascade,
  titulo       text not null,
  texto        text not null default '',
  link         text not null default '',
  lida         boolean not null default false,
  push_enviado boolean not null default false,
  criado_em    timestamptz not null default now()
);
create index if not exists notificacoes_membro_idx on public.notificacoes (membro_id, criado_em desc);
alter table public.notificacoes enable row level security;
revoke all on public.notificacoes from anon, authenticated;
grant select, delete on public.notificacoes to authenticated;
grant update (lida) on public.notificacoes to authenticated;
drop policy if exists noti_sel on public.notificacoes;
drop policy if exists noti_upd on public.notificacoes;
drop policy if exists noti_del on public.notificacoes;
create policy noti_sel on public.notificacoes for select using (membro_id = auth.uid());
create policy noti_upd on public.notificacoes for update using (membro_id = auth.uid()) with check (membro_id = auth.uid());
create policy noti_del on public.notificacoes for delete using (membro_id = auth.uid());

-- envia para uma pessoa (uso interno)
create or replace function public.notificar(p_membro uuid, p_titulo text, p_texto text, p_link text default '')
returns void language sql security definer set search_path = public as $$
  insert into notificacoes (membro_id, titulo, texto, link) values (p_membro, p_titulo, coalesce(p_texto, ''), coalesce(p_link, ''));
$$;
-- envia para um grupo: 'masters' | 'cantina_coord' | 'todos' (sem mandar para quem fez a ação)
create or replace function public.notificar_grupo(p_grupo text, p_titulo text, p_texto text, p_link text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into notificacoes (membro_id, titulo, texto, link)
  select distinct m.id, p_titulo, coalesce(p_texto, ''), coalesce(p_link, '')
  from membros m
  where m.status = 'ativo'
    and m.id is distinct from auth.uid()
    and case p_grupo
          when 'masters' then m.master
          when 'cantina_coord' then exists (select 1 from membro_ministerios mm join ministerios mi on mi.id = mm.ministerio_id
                                            where mm.membro_id = m.id and mi.modulo = 'cantina' and mm.papel = 'coordenador')
          when 'todos' then true
          else false end;
end $$;
revoke execute on function public.notificar(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.notificar_grupo(text, text, text, text) from public, anon, authenticated;

-- cadastro novo / cadastro aprovado
create or replace function public.trg_noti_membro() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and new.status = 'pendente' then
    perform notificar_grupo('masters', 'Novo cadastro aguardando aprovação', new.nome || ' enviou a ficha de membro.', 'admin');
  elsif tg_op = 'UPDATE' and old.status = 'pendente' and new.status = 'ativo' then
    perform notificar(new.id, 'Cadastro aprovado', 'Bem-vindo(a) ao sistema da Igreja Geração Livre!', 'inicio');
  end if;
  return null;
end $$;
drop trigger if exists noti_membro on public.membros;
create trigger noti_membro after insert or update of status on public.membros for each row execute function public.trg_noti_membro();

-- incluído em ministério
create or replace function public.trg_noti_ministerio() returns trigger
language plpgsql security definer set search_path = public as $$
declare mi ministerios;
begin
  select * into mi from ministerios where id = new.ministerio_id;
  perform notificar(new.membro_id, 'Novo ministério',
    'Você foi incluído no ministério ' || mi.nome || case when mi.modulo = 'cantina' then ' como ' || coalesce(new.papel, 'vendedor') else '' end || '.',
    case when mi.modulo = 'cantina' then 'cantina' else 'inicio' end);
  return null;
end $$;
drop trigger if exists noti_ministerio on public.membro_ministerios;
create trigger noti_ministerio after insert on public.membro_ministerios for each row execute function public.trg_noti_ministerio();

-- estoque baixo (quando cruza o mínimo)
create or replace function public.trg_noti_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'revenda' and new.ativo and new.minimo > 0
     and old.estoque > old.minimo and new.estoque <= new.minimo then
    perform notificar_grupo('cantina_coord', 'Estoque baixo: ' || new.nome,
      case when new.estoque <= 0 then 'Acabou o estoque.' else 'Restam ' || qtd_txt(new.estoque) || ' ' || new.unidade || ' (mínimo ' || qtd_txt(new.minimo) || ').' end, 'cantina');
  end if;
  return null;
end $$;
drop trigger if exists noti_estoque on public.produtos;
create trigger noti_estoque after update of estoque on public.produtos for each row execute function public.trg_noti_estoque();

-- caixa fechado
create or replace function public.trg_noti_caixa() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_total numeric; v_dif numeric := coalesce(new.diferenca, 0);
begin
  if old.status = 'aberto' and new.status = 'fechado' then
    select coalesce(sum(total), 0) into v_total from vendas where caixa_id = new.id;
    perform notificar_grupo('cantina_coord', 'Caixa fechado: ' || new.evento,
      'Vendido ' || brl(v_total) || ' · ' || case when abs(v_dif) < 0.005 then 'dinheiro conferido' when v_dif > 0 then 'sobra de ' || brl(v_dif) else 'falta de ' || brl(abs(v_dif)) end || '.', 'cantina');
  end if;
  return null;
end $$;
drop trigger if exists noti_caixa on public.caixas;
create trigger noti_caixa after update of status on public.caixas for each row execute function public.trg_noti_caixa();

-- comunicado: master para todos ou para um ministério; coordenador para o próprio ministério
create or replace function public.enviar_comunicado(p_titulo text, p_texto text, p_ministerio uuid default null)
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if coalesce(trim(p_titulo), '') = '' then raise exception 'Informe o título do comunicado.'; end if;
  if not (eh_master() or (p_ministerio is not null and exists (
      select 1 from membro_ministerios where membro_id = auth.uid() and ministerio_id = p_ministerio and papel = 'coordenador'))) then
    raise exception 'Você não pode enviar comunicados para este grupo.';
  end if;
  insert into notificacoes (membro_id, titulo, texto, link)
  select m.id, trim(p_titulo), coalesce(trim(p_texto), ''), 'inicio'
  from membros m
  where m.status = 'ativo'
    and (p_ministerio is null or exists (select 1 from membro_ministerios mm where mm.membro_id = m.id and mm.ministerio_id = p_ministerio));
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.enviar_comunicado(text, text, uuid) from public, anon;
grant execute on function public.enviar_comunicado(text, text, uuid) to authenticated;

-- ---------- PUSH (avisos no celular) ----------
create table if not exists public.push_inscricoes (
  id        uuid primary key default gen_random_uuid(),
  membro_id uuid not null references public.membros(id) on delete cascade,
  endpoint  text not null unique,
  p256dh    text not null,
  auth      text not null,
  criado_em timestamptz not null default now()
);
alter table public.push_inscricoes enable row level security;
revoke all on public.push_inscricoes from anon, authenticated;
grant select on public.push_inscricoes to authenticated;
drop policy if exists push_sel on public.push_inscricoes;
create policy push_sel on public.push_inscricoes for select using (membro_id = auth.uid());

create or replace function public.registrar_push(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not membro_ativo() then raise exception 'Acesso não liberado.'; end if;
  if p_endpoint !~ '^https://' then raise exception 'Inscrição inválida.'; end if;
  delete from push_inscricoes where endpoint = p_endpoint;
  insert into push_inscricoes (membro_id, endpoint, p256dh, auth) values (auth.uid(), p_endpoint, p_p256dh, p_auth);
end $$;
create or replace function public.remover_push(p_endpoint text) returns void
language sql security definer set search_path = public as $$
  delete from push_inscricoes where endpoint = p_endpoint and membro_id = auth.uid();
$$;
revoke execute on function public.registrar_push(text, text, text) from public, anon;
revoke execute on function public.remover_push(text) from public, anon;
grant execute on function public.registrar_push(text, text, text) to authenticated;
grant execute on function public.remover_push(text) to authenticated;

-- chaves do push: geradas pela função de envio; ninguém lê pela API
create table if not exists public.push_config (chave text primary key, valor jsonb not null);
alter table public.push_config enable row level security;
revoke all on public.push_config from anon, authenticated;

-- cada notificação nova chama a função de envio (depois de gravada)
do $$ begin
  create extension if not exists pg_net;
exception when others then raise notice 'pg_net indisponível: %', sqlerrm; end $$;
create or replace function public.trg_push_notificacao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform net.http_post(
      url := 'https://hqnuzldncgqfvvhuoyrn.supabase.co/functions/v1/enviar-push',
      body := jsonb_build_object('id', new.id),
      headers := '{"Content-Type":"application/json"}'::jsonb);
  exception when others then null; -- sem push, a notificação continua no sino
  end;
  return null;
end $$;
revoke execute on function public.trg_push_notificacao() from public, anon, authenticated;
drop trigger if exists push_notificacao on public.notificacoes;
create trigger push_notificacao after insert on public.notificacoes for each row execute function public.trg_push_notificacao();

-- ---------- ANIVERSARIANTES ----------
create or replace function public.aniversariantes(p_mes integer default null)
returns table (id uuid, nome text, dia integer, mes integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not membro_ativo() then return; end if;
  return query
    select m.id, m.nome, extract(day from m.nascimento)::int, extract(month from m.nascimento)::int
    from membros m
    where m.status = 'ativo' and m.nascimento is not null
      and extract(month from m.nascimento) = coalesce(p_mes, extract(month from (now() at time zone 'America/Cuiaba')))
    order by 3, 2;
end $$;
revoke execute on function public.aniversariantes(integer) from public, anon;
grant execute on function public.aniversariantes(integer) to authenticated;

-- aviso do dia (roda às 7h de Cuiabá)
create or replace function public.notificar_aniversarios() returns void
language plpgsql security definer set search_path = public as $$
declare hoje date := (now() at time zone 'America/Cuiaba')::date; v_nomes text; r record;
begin
  select string_agg(nome, ', ' order by nome) into v_nomes from membros
   where status = 'ativo' and nascimento is not null
     and extract(month from nascimento) = extract(month from hoje) and extract(day from nascimento) = extract(day from hoje);
  if v_nomes is null then return; end if;
  for r in select id from membros where status = 'ativo'
             and nascimento is not null and extract(month from nascimento) = extract(month from hoje) and extract(day from nascimento) = extract(day from hoje) loop
    perform notificar(r.id, 'Feliz aniversário! 🎉', 'A Igreja Geração Livre celebra a sua vida hoje. Deus abençoe o seu novo ano!', 'inicio');
  end loop;
  insert into notificacoes (membro_id, titulo, texto, link)
  select m.id, 'Aniversário hoje 🎂', 'Hoje é aniversário de ' || v_nomes || '. Mande uma mensagem de carinho!', 'inicio'
  from membros m
  where m.status = 'ativo'
    and not (m.nascimento is not null and extract(month from m.nascimento) = extract(month from hoje) and extract(day from m.nascimento) = extract(day from hoje));
end $$;
revoke execute on function public.notificar_aniversarios() from public, anon, authenticated;

-- ---------- AUDITORIA (quem fez o quê) ----------
create table if not exists public.auditoria (
  id          bigserial primary key,
  quando      timestamptz not null default now(),
  membro_id   uuid,
  tabela      text not null,
  acao        text not null,
  registro_id text,
  antes       jsonb,
  depois      jsonb
);
create index if not exists auditoria_quando_idx on public.auditoria (quando desc);
alter table public.auditoria enable row level security;
revoke all on public.auditoria from anon, authenticated;
grant select on public.auditoria to authenticated;
drop policy if exists aud_sel on public.auditoria;
create policy aud_sel on public.auditoria for select using (eh_master());

create or replace function public.trg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare a jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
        d jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
        j jsonb := coalesce(d, a);
begin
  if tg_op = 'UPDATE' then
    if a = d then return null; end if;
    -- mudança só de estoque (venda, compra, ajuste) já aparece em vendas, despesas e ajustes
    if tg_table_name = 'produtos' and (a - 'estoque') = (d - 'estoque') then return null; end if;
  end if;
  insert into auditoria (membro_id, tabela, acao, registro_id, antes, depois)
  values (auth.uid(), tg_table_name, lower(tg_op),
          coalesce(j->>'id', (j->>'membro_id') || '/' || (j->>'ministerio_id')), a, d);
  return null;
end $$;
revoke execute on function public.trg_auditoria() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['membros','membro_ministerios','ministerios','produtos','caixas','vendas','despesas'] loop
    execute format('drop trigger if exists auditoria on public.%I', t);
    execute format('create trigger auditoria after insert or update or delete on public.%I for each row execute function public.trg_auditoria()', t);
  end loop;
end $$;

-- ajuste manual de estoque entra na auditoria
create or replace function public.trg_auditoria_mov() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo not in ('venda', 'compra', 'estorno de venda', 'estorno de compra') then
    insert into auditoria (membro_id, tabela, acao, registro_id, antes, depois)
    values (auth.uid(), 'movimentos', 'insert', new.produto_id::text, null, to_jsonb(new));
  end if;
  return null;
end $$;
revoke execute on function public.trg_auditoria_mov() from public, anon, authenticated;
drop trigger if exists auditoria on public.movimentos;
create trigger auditoria after insert on public.movimentos for each row execute function public.trg_auditoria_mov();

-- ---------- BACKUPS ----------
create table if not exists public.backups (
  id        bigserial primary key,
  criado_em timestamptz not null default now(),
  tipo      text not null default 'semanal',
  tamanho   integer,
  dados     jsonb not null
);
alter table public.backups enable row level security;
revoke all on public.backups from anon, authenticated;
grant select on public.backups to authenticated;
drop policy if exists bk_sel on public.backups;
create policy bk_sel on public.backups for select using (eh_master());

create or replace function public.backup_dados() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'sistema', 'IGL · Sistema da Igreja Geração Livre',
    'gerado_em', now(),
    'ministerios',        (select coalesce(jsonb_agg(t), '[]') from ministerios t),
    'membros',            (select coalesce(jsonb_agg(t), '[]') from membros t),
    'membro_ministerios', (select coalesce(jsonb_agg(t), '[]') from membro_ministerios t),
    'produtos',           (select coalesce(jsonb_agg(t), '[]') from produtos t),
    'caixas',             (select coalesce(jsonb_agg(t), '[]') from caixas t),
    'vendas',             (select coalesce(jsonb_agg(t), '[]') from vendas t),
    'despesas',           (select coalesce(jsonb_agg(t), '[]') from despesas t),
    'movimentos',         (select coalesce(jsonb_agg(t), '[]') from movimentos t),
    'exclusoes',          (select coalesce(jsonb_agg(t), '[]') from exclusoes t));
$$;
revoke execute on function public.backup_dados() from public, anon, authenticated;

create or replace function public.backup_agora() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not eh_master() then raise exception 'Somente usuários master baixam backups.'; end if;
  return backup_dados();
end $$;
revoke execute on function public.backup_agora() from public, anon;
grant execute on function public.backup_agora() to authenticated;

-- rotina semanal: guarda uma cópia, mantém as 8 últimas e limpa o que é antigo
create or replace function public.rotina_semanal() returns void
language plpgsql security definer set search_path = public as $$
declare b jsonb := backup_dados();
begin
  insert into backups (tipo, tamanho, dados) values ('semanal', length(b::text), b);
  delete from backups where id not in (select id from backups order by criado_em desc limit 8);
  delete from notificacoes where criado_em < now() - interval '120 days';
  delete from auditoria where quando < now() - interval '2 years';
end $$;
revoke execute on function public.rotina_semanal() from public, anon, authenticated;

-- agendamentos (horário UTC): backup domingo 02h e aniversários 07h, horário de Cuiabá
do $$ begin
  create extension if not exists pg_cron;
  perform cron.unschedule(jobid) from cron.job where jobname in ('igl-rotina-semanal', 'igl-aniversarios');
  perform cron.schedule('igl-rotina-semanal', '0 6 * * 0', 'select public.rotina_semanal()');
  perform cron.schedule('igl-aniversarios', '0 11 * * *', 'select public.notificar_aniversarios()');
exception when others then raise notice 'pg_cron indisponível: %', sqlerrm; end $$;
