# IGL · Sistema da Igreja Geração Livre

Sistema da igreja com login único para todos os membros. Cada membro preenche a própria ficha cadastral, um administrador (master) aprova e define os ministérios, e cada ministério abre o seu módulo. O primeiro módulo é a **Cantina Amor à Casa**.

- **No ar:** https://sistemageracaolivre-sketch.github.io/sistema-igl/
- **Banco:** Supabase, projeto `hqnuzldncgqfvvhuoyrn`

## Como funciona

1. **Entrar:** com Google ou com usuário e senha. Quem não tem conta pode criar uma.
2. **Ficha cadastral:** obrigatória no primeiro acesso, com dados pessoais, contato, endereço (o CEP preenche a rua sozinho) e vida na igreja, mais a autorização de uso dos dados (LGPD).
3. **Aprovação:** a pessoa fica "aguardando aprovação" até um master ativar o cadastro em **Membros e acessos** e marcar os ministérios. O primeiro cadastro do sistema já entra como master.
4. **Módulos:** abrem conforme o ministério. Na Cantina, o papel é *vendedor* (caixa e vendas) ou *coordenador* (tudo da cantina).

Privacidade: cada membro vê só a própria ficha, e os masters veem todas.

## Arquivos

| Arquivo | Para quê |
|---|---|
| `index.html` | O sistema inteiro |
| `manifest.webmanifest`, `sw.js`, `icon-*.png` | Instalação como app e uso sem internet |
| `supabase.sql` | Banco completo. Pode ser rodado de novo sem apagar dados |

## Atualizações

Ao publicar um `index.html` novo, troque a versão em `sw.js` (`igl-v3` para `igl-v4`...) para os celulares baixarem a versão nova.
