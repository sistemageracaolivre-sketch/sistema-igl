-- IGL · Cantina · atualização de preços pelo cardápio (13/12/2026)
update public.produtos p set preco = v.preco, ativo = true
from (values
  ('Energético lata',        8.00),
  ('Energético 2 litros',   20.00),
  ('Coca-Cola 1,5 L',       14.00),
  ('Coca-Cola lata',         6.00),
  ('Coca-Cola Zero 1,5 L',  14.00),
  ('Coca-Cola Zero lata',    6.00),
  ('Guaraná lata',           5.00),
  ('Guaraná 1 L',           10.00),
  ('Kapo uva',               5.00),
  ('Kapo laranja',           5.00),
  ('Kapo morango',           5.00),
  ('Skini',                  3.00),
  ('Pipoca doce',            4.00),
  ('Batata Ruffles',         8.00),
  ('Doritos',                8.00),
  ('Torcida',                5.00),
  ('Balinha de iogurte',     0.50),
  ('Goma de mascar',         1.50),
  ('Bubbaloo',               0.50),
  ('Pirulito de chiclete',   0.50),
  ('Pirulito pinta-língua',  0.50)
) as v(nome, preco)
where p.nome = v.nome;

select nome, preco, custo, ativo, estoque from public.produtos order by categoria, nome;
