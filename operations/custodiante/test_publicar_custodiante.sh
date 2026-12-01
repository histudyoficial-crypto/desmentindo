#!/usr/bin/env bash
# Ensaio local do publicar-custodiante: servidor FTP (pyftpdlib) + HTTP (python http.server) em 127.0.0.1, num HOME temporário.
# Nada sai da máquina; nenhuma credencial real. Requer: lftp, python3 com pyftpdlib, node 20+, git.
#   bash operations/custodiante/test_publicar_custodiante.sh
set -euo pipefail
SRC=$(cd "$(dirname "$0")/../.." && pwd -P)
T=$(mktemp -d); trap 'kill $FTPD $HTTPD 2>/dev/null || true; rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME"
ok=0; fail=0; pass() { echo "PASS  $*"; ok=$((ok+1)); }; bad() { echo "FALHA $*"; fail=$((fail+1)); }
# Clone de teste com origin igual ao real (o script recusa outro origin)
git clone -q "$SRC" "$T/clone"; git -C "$T/clone" remote set-url origin https://github.com/histudyoficial-crypto/desmentindo
cd "$T/clone"
# "Produção" simulada: o que o deploy atual publica hoje (inclui automation/, como no ar)
mkdir -p "$T/ftp/public_html"
git archive HEAD | tar -x -C "$T/ftp/public_html"
rm -rf "$T/ftp/public_html"/{control,operations,reports,command-center,public-ui,.github} "$T/ftp/public_html/README.md" "$T/ftp/public_html/CLAUDE.md"
[[ -f "$T/ftp/public_html/automation/publisher_runtime.py" ]] || { echo "pré-condição: automation/ ausente no simulado"; exit 1; }
python3 - "$T/ftp" >"$T/ftpd.log" 2>&1 <<'EOF' &
import sys
from pyftpdlib.authorizers import DummyAuthorizer
from pyftpdlib.handlers import FTPHandler
from pyftpdlib.servers import FTPServer
a = DummyAuthorizer(); a.add_user("u", "senha-de-teste", sys.argv[1], perm="elradfmwMT")
h = FTPHandler; h.authorizer = a; h.passive_ports = range(30000, 30050)
FTPServer(("127.0.0.1", 2121), h).serve_forever()
EOF
FTPD=$!
( cd "$T/ftp/public_html" && exec python3 -m http.server 8099 --bind 127.0.0.1 ) >"$T/httpd.log" 2>&1 & HTTPD=$!
printf 'machine 127.0.0.1 login u password senha-de-teste\n' >"$HOME/.netrc"; chmod 600 "$HOME/.netrc"
sleep 2
export DESMENTINDO_CUSTODIANTE_TESTE=1 SITE_URL_TESTE=http://127.0.0.1:8099 FTP_PORT_TESTE=2121 FTP_HOST=127.0.0.1 FTP_PROTOCOL=ftp
S=operations/custodiante/publicar-custodiante
st() { curl -s -m 10 -o /dev/null -w '%{http_code}' "$1"; }

# 1. conferir
bash $S conferir >"$T/c.log" 2>&1 && pass "conferir: pacote gerado" || { bad "conferir"; cat "$T/c.log"; exit 1; }
P="$HOME/desmentindo-backup/pacote-$(git rev-parse HEAD)/pacote"
[[ ! -e "$P/automation" && -z "$(find "$P" -name '*.py' -print -quit)" ]] && pass "pacote sem automation/ e sem .py" || bad "pacote contém automation/.py"
[[ ! -e "$P/public-ui" && ! -e "$P/operations" ]] && pass "pacote sem public-ui/ e operations/" || bad "pacote com diretórios internos"

# 2. subpasta isolada: backup → enviar → readback → rollback
export FTP_SERVER_DIR=/public_html/_homolog-ensaio/
bash $S backup >"$T/b1.log" 2>&1; B1=$(cat "$HOME/desmentindo-backup/ULTIMO")
( unset DECISION_REF; bash $S enviar "$B1" >/dev/null 2>&1 ) && bad "enviar sem DECISION_REF aceito" || pass "enviar sem DECISION_REF recusado"
DECISION_REF=ENSAIO-LOCAL bash $S enviar "$B1" >"$T/e1.log" 2>&1 && pass "enviar na subpasta" || { bad "enviar subpasta"; tail "$T/e1.log"; }
bash $S readback "$B1" >"$T/r1.log" 2>&1 && pass "readback subpasta: $(grep -o 'readback: [^(]*' "$T/r1.log")" || { bad "readback subpasta"; tail "$T/r1.log"; }
[[ "$(st http://127.0.0.1:8099/_homolog-ensaio/index.html)" == 200 ]] && pass "subpasta servida" || bad "subpasta não servida"
echo REMOVER | DECISION_REF=ENSAIO-LOCAL bash $S rollback "$B1" >"$T/rb1.log" 2>&1 && pass "rollback subpasta" || { bad "rollback subpasta"; tail "$T/rb1.log"; }
[[ "$(st http://127.0.0.1:8099/_homolog-ensaio/index.html)" == 404 ]] && pass "rollback removeu os arquivos novos (404)" || bad "arquivos novos ainda servidos"

# 3. raiz: backup → enviar → readback → remover-automation → rollback
export FTP_SERVER_DIR=/public_html/
bash $S backup >"$T/b2.log" 2>&1; B2=$(cat "$HOME/desmentindo-backup/ULTIMO")
[[ -f "$B2/remoto/automation/publisher_runtime.py" ]] && pass "backup da raiz preserva automation/ (para rollback)" || bad "backup sem automation/"
DECISION_REF=ENSAIO-LOCAL bash $S enviar "$B2" >"$T/e2.log" 2>&1 && pass "enviar na raiz (sem exclusão)" || bad "enviar raiz"
bash $S readback "$B2" >"$T/r2.log" 2>&1 && pass "readback raiz: $(grep -o 'readback: [^(]*' "$T/r2.log")" || { bad "readback raiz"; tail "$T/r2.log"; }
[[ "$(st http://127.0.0.1:8099/automation/publisher_runtime.py)" == 200 ]] && pass "antes: automation servido (200), como em produção" || bad "pré-condição"
( echo nao | DECISION_REF=ENSAIO-LOCAL bash $S remover-automation "$B2" >/dev/null 2>&1 ) && bad "remoção sem confirmação aceita" || pass "remoção sem confirmação recusada"
echo REMOVER | DECISION_REF=ENSAIO-LOCAL bash $S remover-automation "$B2" >"$T/ra.log" 2>&1 && pass "remover-automation" || { bad "remover-automation"; tail "$T/ra.log"; }
[[ "$(st http://127.0.0.1:8099/automation/publisher_runtime.py)" == 404 ]] && pass "depois: automation/publisher_runtime.py → 404" || bad "automation ainda servido"
echo REMOVER | DECISION_REF=ENSAIO-LOCAL bash $S rollback "$B2" >"$T/rb2.log" 2>&1 && pass "rollback raiz (readback do backup)" || { bad "rollback raiz"; tail "$T/rb2.log"; }
[[ "$(st http://127.0.0.1:8099/automation/publisher_runtime.py)" == 200 ]] && pass "rollback restaurou o estado anterior (automation de volta)" || bad "rollback incompleto"

# 4. negativos
( FTP_SERVER_DIR=/public_html/outra/ bash $S backup >/dev/null 2>&1 ) && bad "subpasta fora do padrão aceita" || pass "subpasta fora de _homolog-* recusada"
echo x >>index.html; ( DECISION_REF=ENSAIO-LOCAL bash $S enviar "$B2" >/dev/null 2>&1 ) && bad "enviar com clone sujo aceito" || pass "enviar com clone alterado recusado"; git checkout -q index.html
grep -rq "senha-de-teste" "$HOME/desmentindo-backup" && bad "senha em arquivo de evidência" || pass "nenhuma senha nos backups e evidências"

echo "== $ok PASS / $fail FALHA"; [[ $fail -eq 0 ]]
