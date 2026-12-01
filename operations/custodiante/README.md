# Publicação pelo custodiante (sem GitHub Actions)

Canal homologado pela FactoryOS (NPI-001; padrão `histudy_site tools/publicar-custodiante`), adaptado ao desmentindo.com.br.

- Usa a conta FTP/FTPS **existente** do custodiante. Não cria credencial.
- A senha só é digitada no `lftp`; nunca vai para argumento, arquivo, chat, Monday ou Vault.
- Publicar continua dependendo dos gates do Desmentindo: Human Gate, merge humano e `DECISION_REF`.

## O que o script garante
- **Origem do pacote:** só publica o commit de `main` limpo que passou em `conferir`. O pacote é gerado pelo mesmo build do `deploy-locaweb.yml`, num worktree separado.
- **Exclusões:** o pacote sai sem os diretórios internos e **sem `automation/` nem `.py`**.
- **Envio:** nunca apaga no envio, porque o `mirror` roda sem `--delete`.
- **Backup:** sempre feito antes; o readback compara byte a byte por HTTP (na raiz, também `public-ui/verify-production.mjs`).
- **Rollback:** restaura o backup e remove os arquivos criados pelo envio, com confirmação digitada.
- **`remover-automation`:** remove do servidor só as cópias de `automation/` já publicadas, com cópia no backup, confirmação digitada e prova HTTP 404/403.

## Primeira execução (exposição de `automation/*.py`)
O `main` (badaf92) é o que está no ar. Para retirar a exposição não é preciso enviar nada:

```bash
export FTP_HOST=… FTP_USER=… FTP_PROTOCOL=ftps FTP_SERVER_DIR=/public_html/   # ftps se a conta aceitar; ftp só na exceção NPI
export DECISION_REF="<referência da autorização>"
bash operations/custodiante/publicar-custodiante backup                       # guarda o estado atual (inclui automation/)
bash operations/custodiante/publicar-custodiante remover-automation "$(cat ~/desmentindo-backup/ULTIMO)"   # digitar REMOVER
```

Se algo der errado: `bash operations/custodiante/publicar-custodiante rollback <BACKUP>`.

## Homologação em subpasta isolada (antes de publicar na raiz)
```bash
export FTP_SERVER_DIR=/public_html/_homolog-$(date -u +%Y%m%d)/
bash operations/custodiante/publicar-custodiante conferir
bash operations/custodiante/publicar-custodiante backup
bash operations/custodiante/publicar-custodiante enviar   "$(cat ~/desmentindo-backup/ULTIMO)"
bash operations/custodiante/publicar-custodiante readback "$(cat ~/desmentindo-backup/ULTIMO)"   # 0 divergências
bash operations/custodiante/publicar-custodiante rollback "$(cat ~/desmentindo-backup/ULTIMO)"   # retira a subpasta
```

## Ensaio local
`bash operations/custodiante/test_publicar_custodiante.sh` sobe servidores FTP e HTTP locais, sem credencial real. Requer lftp e pyftpdlib.

Resultado em 01/12/2026: **21/21 PASS**.
- Readback 1162/1162.
- Rollback da subpasta e da raiz.
- `automation/publisher_runtime.py` 200 → 404 → 200 (no rollback).
- Negativos recusados: sem DECISION_REF, clone alterado, subpasta fora do padrão, remoção sem confirmação.
