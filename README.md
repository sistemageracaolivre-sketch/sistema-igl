# Amor à Casa · Sistema IGL — implantação

## Arquivos

| Arquivo | Para quê |
|---|---|
| `index.html` | O sistema inteiro |
| `manifest.webmanifest`, `sw.js`, `icon-*.png` | Instalação como app (PWA) e funcionamento sem internet |
| `supabase.sql` | Banco de dados, regras de acesso e automações. Roda uma vez no Supabase |

## 1. Supabase

1. Em supabase.com, crie um projeto novo (sugestão: `igl-cantina`, região São Paulo).
2. Abra **SQL Editor → New query**, cole todo o `supabase.sql` e clique em **Run**. O script pode ser rodado de novo sem apagar dados.
3. Em **Authentication → Sign In / Providers → Email**:
   - Email: **ligado**
   - **Confirm email: desligado** (o login é por usuário e nenhum e-mail é enviado)
   - "Allow new users to sign up" fica **ligado**, porque é assim que o master cria os membros. Quem se cadastrar por fora não acessa nada sem estar na tabela de membros.
4. Em **Project Settings → API**, copie a **Project URL** e a chave **anon public**.
5. No `index.html`, perto do início do script, cole os dois valores:

```js
const SUPABASE_URL = 'https://xxxxxxxx.supabase.co';
const SUPABASE_KEY = 'eyJhbGciOi...';
```

A chave anon pode ficar no código público. Quem protege os dados são as regras (RLS) do `supabase.sql`.

## 2. GitHub Pages

1. Crie um repositório (sugestão: `amor-a-casa-igl`).
2. Envie para a raiz: `index.html`, `manifest.webmanifest`, `sw.js` e os três `icon-*.png`. O `supabase.sql` e este guia são opcionais.
3. Em **Settings → Pages**, escolha **Deploy from a branch**, a branch `main` e a pasta `/ (root)`.
4. Em 1 ou 2 minutos o sistema fica no ar em `https://SEU-USUARIO.github.io/amor-a-casa-igl/`.

## 3. Primeiro acesso

1. Abra o link. Com o banco vazio, aparece a tela **Primeiro acesso**: crie o seu usuário master.
2. Em **Membros e acessos → + Novo membro**, cadastre cada pessoa com usuário, senha e ministérios.
   - Para a cantina, marque **Cantina** e escolha o papel:
     - **Vendedor**: caixa e as próprias vendas
     - **Coordenador**: tudo da cantina (despesas, estoque, análises e exclusões)
3. No celular, abra o link e use **Adicionar à tela inicial** para instalar como app.

## Como a cantina funciona

- **Caixa:** abra no começo do culto ou evento, com o troco inicial. Toda venda fica ligada a ele. No fim, conte o dinheiro da gaveta e feche: o sistema mostra se sobrou ou faltou.
- **Vendas sem internet:** a venda fica guardada no aparelho ("1 venda a enviar") e é enviada sozinha quando a conexão volta. Para fechar o caixa é preciso estar online.
- **Exclusões:** só o coordenador exclui, sempre com motivo, e fica registrado quem excluiu e quando.
- **Senha esquecida:** um usuário master define uma nova em **Membros → Editar**.

## Atualizações

Sempre que publicar um `index.html` novo, troque a versão em `sw.js` (`igl-v2` para `igl-v3` e assim por diante). Assim os celulares baixam a versão nova.
