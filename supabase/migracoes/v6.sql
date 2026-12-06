
-- =====================================================================
--  IGL · migração v6 — aniversariantes visíveis só para o master
-- =====================================================================
create or replace function public.aniversariantes(p_mes integer default null)
returns table (id uuid, nome text, dia integer, mes integer)
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_master() then return; end if;
  return query
    select m.id, m.nome, extract(day from m.nascimento)::int, extract(month from m.nascimento)::int
    from membros m
    where m.status = 'ativo' and m.nascimento is not null
      and extract(month from m.nascimento) = coalesce(p_mes, extract(month from (now() at time zone 'America/Cuiaba')))
    order by 3, 2;
end $$;

-- aviso do dia: parabéns para o aniversariante; lista do dia só para os masters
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
  select m.id, 'Aniversário hoje 🎂', 'Hoje é aniversário de ' || v_nomes || '.', 'inicio'
  from membros m
  where m.status = 'ativo' and m.master
    and not (m.nascimento is not null and extract(month from m.nascimento) = extract(month from hoje) and extract(day from m.nascimento) = extract(day from hoje));
end $$;
revoke execute on function public.notificar_aniversarios() from public, anon, authenticated;
