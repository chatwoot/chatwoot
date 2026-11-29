# Delta local

Arquivos aditivos. Nenhum arquivo do upstream é modificado.

- config/initializers/zzz_premium_unlock.rb
- Dockerfile.premium
- docker-compose.premium.yml
- scripts/apply-premium.sh
- scripts/upgrade-premium.sh
- scripts/sync-develop.sh
- .github/workflows/premium-sync.yml

Build: ./scripts/apply-premium.sh <tag>
Upgrade seguro (manual, com backup): ./scripts/upgrade-premium.sh [tag]
Sync develop/main (sem tocar premium): ./scripts/sync-develop.sh
Rollback: trocar a imagem para chatwoot/chatwoot:<tag> e recriar
Desligar sem remover: PREMIUM_UNLOCK_DISABLE=1

## Automação

O workflow `Premium sync & deploy` roda todo domingo 06:00 (São Paulo) e também
por `workflow_dispatch` (com `target_tag` opcional):

1. espelha `develop` com o upstream (best-effort: o `GITHUB_TOKEN` não tem o
   escopo `workflows`, então mudanças em `.github/workflows` exigem sync local);
2. faz merge `--no-ff` da tag mais recente na `premium`, cria `premium-<tag>` e
   faz push;
3. no VPS (`/opt/chatwoot`): `git reset --hard origin/premium`, reaplica os
   ajustes locais do compose, roda `apply-premium.sh`, migra e sobe.

O canário do `apply-premium.sh` precisa imprimir `plano=enterprise`; caso
contrário o deploy falha antes de seguir.

## Ajustes específicos do servidor (não versionados)

`apply-premium.sh` (e o workflow) reaplicam em `docker-compose.production.yaml`:

- `POSTGRES_PASSWORD=${POSTGRES_PASSWORD}` (evita senha vazia);
- porta do rails em `3000:3000` (proxy na frente).

Por isso o deploy pode usar `git reset --hard` sem perder a configuração.

## `.env`

O `apply-premium.sh` faz `source .env`. Valores com espaço, `<`, `>` ou `&`
precisam de aspas, senão o shell quebra, por exemplo:

```
MAILER_SENDER_EMAIL="Chatwoot <nao-responda@dominio.com>"
```

## Backup

No VPS, `/usr/local/bin/chatwoot-backup.sh` roda diariamente via cron (06:30
horário do servidor), grava `pg_dump` comprimido em `/backup` e mantém 14 dias.
Restauração testada em banco descartável (`restore_test`).

## Verificação

```
docker compose -f docker-compose.production.yaml -f docker-compose.premium.yml exec -T rails \
  bundle exec rails runner 'print({v: Chatwoot.config[:version], plan: ChatwootHub.pricing_plan, paid: ChatwootApp.self_hosted_paid?, sla: Account.first&.feature_enabled?(:sla)}.inspect)'
```

Esperado: versão atual, `plan: "enterprise"`, `paid: true`, `sla: true`.
