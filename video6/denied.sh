#!/bin/bash
# The experiments for video 6.   bash denied.sh build | all   Result: denied.txt   The same requests to the same app twice; only the error class differs (profile demo = the desk that catches everything).
# All keys and passes are made up for one run and never printed.
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")" || exit 1; W=$(pwd -W); N=bank-lab; S=$N-v6
if [ "${1:-}" = build ]; then mkdir -p app; cp -r ../lab/pom.xml ../lab/src app/; cp extra/Oops.java app/src/main/java/bank/; cp extra/application-office.yaml app/src/main/resources/
  sed -i 's#String report() {#String report() { org.slf4j.LoggerFactory.getLogger("report").info("REPORT OPENED");#' app/src/main/java/bank/TransferController.java; grep -c 'REPORT OPENED' app/src/main/java/bank/TransferController.java   # proof: does the method run?
  docker run --rm --name $S-mvn -m 1500m --cpus 4 -v "$W/app:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package -Dmaven.test.skip=true; exit; fi
K=$(cygpath -m "$(mktemp -d)"); [ -d "$K" ] || exit 1; mkdir "$K"/{pass,web}; PW=$(openssl rand -hex 12); q() { docker exec -i $N-db psql -U postgres -v ON_ERROR_STOP=1 -qtA "$@"; }
clean() { for x in "database if exists deny_typed with (force)" "database if exists deny_greedy with (force)" "role if exists deny_app"; do echo "drop $x;" | q >/dev/null 2>&1; done; }
end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; clean; docker stop $N-db >/dev/null; rm -rf "${K:?}"; }; trap end EXIT
bash ../lab/lab.sh db; clean; printf '%s\n' "create role deny_app login password '$PW';" "create database deny_typed owner deny_app;" "create database deny_greedy owner deny_app;" | q
# the pass office: one key pair, its public key in a list; and a stranger's key that is in no list
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }; for k in office stranger; do openssl genrsa -out "$K/$k.pem" 2048 2>/dev/null; done
printf '{"keys":[{"kty":"RSA","kid":"k1","use":"sig","alg":"RS256","e":"AQAB","n":"%s"}]}' "$(openssl rsa -in "$K/office.pem" -noout -modulus | cut -d= -f2 | xxd -r -p | b64)" > "$K/web/keys.json"; docker run -d --name $S-office --network $N --network-alias office -m 64m -v "$K/web:/usr/share/nginx/html:ro" nginx:1.30-alpine >/dev/null
NOW=$(date +%s); body() { printf '{"iss":"%s","sub":"%s","aud":"%s","scope":"%s","nbf":%s,"exp":%s}' "${4:-https://office.bank.example}" "$1" "${3:-bank}" "$2" $((NOW + ${5:--60})) $((NOW + ${6:-900})) | b64; }
make() { local h b; h=$(printf '{"alg":"RS256","kid":"k1"}' | b64); b=$2; printf '%s.%s.%s' "$h" "$b" "$(printf '%s.%s' "$h" "$b" | openssl dgst -sha256 -sign "$K/$3.pem" -binary | b64)" > "$K/pass/$1"; }
make maya "$(body maya 'read transfer')" office; make reader "$(body maya read)" office; make leo "$(body leo 'read transfer')" office; make ana "$(body ana manager)" office
make stranger "$(body maya manager)" stranger; make other-issuer "$(body maya manager bank https://other.example)" office; make other-app "$(body maya manager shop)" office; make ended "$(body maya manager bank '' -7200 -3600)" office; make too-early "$(body maya manager bank '' 3600 7200)" office
IFS=. read -r h b s < "$K/pass/maya"; printf '%s.%s.%s' "$h" "$(body maya 'read transfer manager')" "$s" > "$K/pass/changed"; printf '%s.%s.' "$(printf '{"alg":"none"}' | b64)" "$(body maya manager)" > "$K/pass/unsigned"
# the requests, the same list for both apps
cat > "$K/pass/ask.sh" <<'Q'
ask() { local n=$1 p=$2 m=$3 u=$4 d=${5:-}; local a=(-s -m 10 -D /tmp/h -o /tmp/b -w '%{http_code}' -X $m); [ -n "$p" ] && a+=(-H "Authorization: Bearer $(cat /p/$p)"); [ -n "$d" ] && a+=(-H 'Content-Type: application/json' -d "$d")
  printf '%-44s %s  %s\n' "$n: $m $u" "$(curl "${a[@]}" localhost:8080$u)" "$(tr -d '\r' < /tmp/h | grep -i '^www-authenticate' | grep -oE 'Bearer|error="[a-z_]+"|error_description="[^"]*"' | tr '\n' ' ' | cut -c1-150)$(grep -c 'private text' /tmp/b | sed 's/^0$//; s/^1$/ PRIVATE TEXT IN THE ANSWER/')"; }
T='{"from":"A1","to":"B2","amount":5}'
ask "no pass" "" GET /report; ask "Maya" maya GET /report; ask "Ana, manager" ana GET /report
for p in changed unsigned stranger other-issuer other-app ended too-early; do ask "$p" $p GET /report; done
ask "read only" reader POST /transfers "$T"; ask "Leo, from Maya's account" leo POST /transfers "$T"
ask "no pass" "" GET /transferz; ask "Maya" maya GET /transferz; ask "a real bug" maya GET /oops
Q
app() { docker run -d --name $S-$1 --network $N -m 700m --cpus 2 -v "$W/app/target:/app:ro" -v "$K/pass:/p:ro" -w /app -e DB_USER=deny_app -e DB_PASSWORD="$PW" -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/deny_$1 -e SPRING_PROFILES_ACTIVE=$2 eclipse-temurin:21-jre java -jar bank.jar >/dev/null; for i in $(seq 200); do docker logs $S-$1 2>&1 | grep -q 'Started BankApp' && return; sleep .25; done; echo "$1 did not start"; docker logs $S-$1 2>&1 | grep -E 'ERROR|Caused' | head -4; }
money() { echo "select string_agg(id || ' ' || balance, ', ' order by id) from account;" | q -d deny_$1; }
one() { app $1 $2; local m; m=$(money $1); docker exec $S-$1 bash /p/ask.sh; echo "money before: $m | after all the refused requests: $(money $1)"; echo "the report method ran: $(docker logs $S-$1 2>&1 | grep -c 'REPORT OPENED') time(s), Ana asked once"
  docker exec $S-$1 bash -c "curl -s -m 10 -o /dev/null -w 'a good transfer (Maya): %{http_code}\n' -H \"Authorization: Bearer \$(cat /p/maya)\" -H 'Content-Type: application/json' -d '{\"from\":\"A1\",\"to\":\"B2\",\"amount\":5}' localhost:8080/transfers"; echo "money after it: $(money $1)"; echo "caught by the desk: $(docker logs $S-$1 2>&1 | grep -A3 'Caught by the complaints desk' | grep -oE '^[a-zA-Z.]+(Exception|NotFound|[$]NoSuchAccount)' | sort | uniq -c | xargs)"; }
one typed office > "$K/o1" 2>&1 & one greedy office,demo > "$K/o2" 2>&1 & wait
{ echo "# $(date -u +%F), Spring Boot 4.2.1, Java 21, PostgreSQL 18.6"; echo "## the desk that catches only what it knows"; cat "$K/o1"; echo "## the desk that catches everything (the only change)"; cat "$K/o2"; } > denied.txt
for p in "$K"/pass/*; do case $p in *.sh) ;; *) grep -qF "$(cut -d. -f2 "$p")" denied.txt && echo "PASS LEAK";; esac; done; cat denied.txt
