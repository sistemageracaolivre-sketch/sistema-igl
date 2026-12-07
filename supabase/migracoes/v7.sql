
-- =====================================================================
--  IGL · migração v7 — aviso de estoque baixo também para quem vendeu
-- =====================================================================
create or replace function public.trg_noti_estoque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'revenda' and new.ativo and new.minimo > 0
     and old.estoque > old.minimo and new.estoque <= new.minimo then
    insert into notificacoes (membro_id, titulo, texto, link)
    select distinct m.id, 'Estoque baixo: ' || new.nome,
      case when new.estoque <= 0 then 'Acabou o estoque.' else 'Restam ' || qtd_txt(new.estoque) || ' ' || new.unidade || ' (mínimo ' || qtd_txt(new.minimo) || ').' end,
      'cantina'
    from membros m
    join membro_ministerios mm on mm.membro_id = m.id and mm.papel = 'coordenador'
    join ministerios mi on mi.id = mm.ministerio_id and mi.modulo = 'cantina'
    where m.status = 'ativo';
  end if;
  return null;
end $$;
revoke execute on function public.trg_noti_estoque() from public, anon, authenticated;
