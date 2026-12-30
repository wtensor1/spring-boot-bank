#!/bin/bash
# The experiments for video 5.   bash secrets.sh build | all   Result: secrets.txt   All names, keys and passwords are made up for one run and never printed.
# Vault here is HashiCorp Vault with certificate login. Azure is NOT tested here.
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")" || exit 1; W=$(pwd -W); N=bank-lab; S=$N-v5
if [ "${1:-}" = build ]; then mkdir -p app; cp -r ../lab/pom.xml ../lab/src app/; cp extra/Secrets.java app/src/main/java/bank/; cp extra/application-vault.yaml app/src/main/resources/
  sed -i 's#^  <dependencies>#  <dependencyManagement><dependencies><dependency><groupId>org.springframework.cloud</groupId><artifactId>spring-cloud-dependencies</artifactId><version>2026.0.1</version><type>pom</type><scope>import</scope></dependency></dependencies></dependencyManagement>\n  <dependencies>\n    <dependency><groupId>org.springframework.cloud</groupId><artifactId>spring-cloud-starter-vault-config</artifactId></dependency>#' app/pom.xml
  docker run --rm --name $S-mvn -m 1500m --cpus 4 -v "$W/app:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package -Dmaven.test.skip=true; exit; fi
K=$(cygpath -m "$(mktemp -d)"); [ -d "$K" ] || exit 1; mkdir "$K"/{id,stranger,expired,pub,vault,work}; r() { openssl rand -hex 12; }; FILE=$(r) ROOT=$(r) P1=$(r) R1=$(r) R2=$(r) A1=$(r) B1=$(r)
q() { docker exec -i $N-db psql -U postgres -v ON_ERROR_STOP=1 -qtA; }
clean() { for x in "database if exists sec_login with (force)" "database if exists sec_rotate with (force)" "database if exists sec_pair with (force)" "role if exists sec_app" "role if exists rot_app" "role if exists bank_a" "role if exists bank_b" "role if exists bank_team"; do echo "drop $x;" | q >/dev/null 2>&1; done; }
end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; clean; docker stop $N-db >/dev/null; rm -rf "${K:?}"; }; trap end EXIT
bash ../lab/lab.sh db; clean
q <<Q
create role sec_app login password '$P1'; create role rot_app login password '$R1'; create role bank_team; create role bank_a login password '$A1' in role bank_team; create role bank_b login password '$B1' in role bank_team;
alter role bank_a set role bank_team; alter role bank_b set role bank_team;
create database sec_login owner sec_app;
create database sec_rotate owner rot_app;
create database sec_pair owner bank_team;
Q
# certificates: one office (CA) for the vault and the app; the stranger comes from another office; the third one has ended
o() { openssl "$@" 2>>"$K/openssl.log"; }; ca() { o req -x509 -newkey rsa:2048 -nodes -keyout "$K/$1.key" -out "$K/$1.pem" -days 2 -subj "/CN=$1"; }; ca office & ca elsewhere & wait
cert() { local d=$K/work/$1 ca=$2 cn=$3; shift 3; o req -newkey rsa:2048 -nodes -keyout "$d.key" -out "$d.csr" -subj "/CN=$cn"; printf "subjectAltName=DNS:$cn\nextendedKeyUsage=clientAuth,serverAuth" > "$d.ext"; o x509 -req -in "$d.csr" -CA "$K/$ca.pem" -CAkey "$K/$ca.key" -extfile "$d.ext" -out "$d.pem" "$@"; }
cert vault office vault -days 2; cert id office bank-app -days 2; cert stranger elsewhere bank-app -days 2; cert expired office bank-app -not_before 20260101000000Z -not_after 20260201000000Z || cert expired office bank-app -days -1
for d in id stranger expired; do o pkcs12 -export -inkey "$K/work/$d.key" -in "$K/work/$d.pem" -out "$K/$d/app.p12" -passout "pass:$FILE"; cp "$K/office.pem" "$K/$d/"; done; echo "expired one ends: $(openssl x509 -in "$K/work/expired.pem" -noout -enddate)"
# the vault: a safe with three drawers this app may open, and one it may not
cp "$K/office.pem" "$K/work/vault.pem" "$K/work/vault.key" "$K/vault/"; echo 'listener "tcp" {
  address = "0.0.0.0:8300"
  tls_cert_file = "/v/vault.pem"
  tls_key_file = "/v/vault.key"
}' > "$K/vault/more.hcl"
docker run -d --name $S-vault --network $N --network-alias vault -m 400m --cap-add IPC_LOCK --user root -v "$K/vault:/v:ro" -e VAULT_ADDR=http://127.0.0.1:8200 -e VAULT_TOKEN="$ROOT" --entrypoint vault hashicorp/vault:2.2.3 server -dev -dev-root-token-id="$ROOT" -config=/v/more.hcl >/dev/null
v() { docker exec -i $S-vault vault "$@"; }; for i in $(seq 40); do v status >/dev/null 2>&1 && break; sleep .25; done; v status >/dev/null || { docker logs $S-vault 2>&1 | tail -5 | sed "s/$ROOT/***/g"; exit 1; }
login() { printf '{"db-user":"%s","db-password":"%s"}' "$2" "$3" | v kv put secret/$1 - >/dev/null; }; login bank sec_app $P1; login rotate rot_app $R1; login pair bank_a $A1; login payroll nobody "$(r)"
for d in bank rotate pair; do printf 'path "secret/data/%s" { capabilities = ["read"] }\n' $d; done | v policy write bank - >/dev/null; v auth enable cert >/dev/null; v write auth/cert/certs/bank certificate=@/v/office.pem allowed_common_names=bank-app token_policies=bank token_ttl=1h >/dev/null
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }; o genrsa -out "$K/k.pem" 2048; o rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub"; H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
app() { local n=$1 id=$2 drawer=$3 db=$4 prof=$5; shift 5; docker run -d --name $S-$n --network $N -m 700m --cpus 2 -v "$W/app/target:/app:ro" -v "$K/pub:/key:ro" -v "$K/$id:/id:ro" -w /app -e ID_FILE_PASSWORD="$FILE" -e DRAWER=$drawer -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/$db -e PASS_OFFICE_KEY=file:/key/office.pub -e SPRING_PROFILES_ACTIVE=vault$prof "$@" eclipse-temurin:21-jre java -jar bank.jar >/dev/null; }
till() { for i in $(seq ${3:-200}); do docker logs $S-$1 2>&1 | grep -qE "$2" && return; [ -n "$(docker ps -q --filter "name=^$S-$1\$")" ] || return; sleep .25; done; echo "never seen: $1 $2"; }; at() { echo "$(($(date +%s) - T0)) s: $*"; }
since() { for i in $(seq 160); do docker logs --since "$2" $S-$1 2>&1 | grep -q "$3" && return; sleep .25; done; echo "never seen after the restart: $1"; }
logins() { app good id bank sec_login ,drawers; app stranger stranger bank sec_login ""; app expired expired bank sec_login ""; till good 'drawer payroll' 200; docker wait $S-stranger $S-expired >/dev/null
  echo "## right certificate"; docker logs $S-good 2>&1 | grep -oE 'Started BankApp|drawer .*'; for x in stranger expired; do echo "## $x certificate: exit $(docker inspect $S-$x --format '{{.State.ExitCode}}')"; docker logs $S-$x 2>&1 | grep -E 'ERROR|FAILED|Exception|Status|denied|rror' | grep -vE '^\s+at ' | cut -c1-330 | awk '!s[$0]++' | head -7; echo "asks the database: $(docker logs $S-$x 2>&1 | grep -c HikariPool)"; done
  echo "## is a value there? asked in the container, value not shown"; for e in "-e DB_PASSWORD=made-up" ""; do docker run --rm $e eclipse-temurin:21-jre bash -c 'test -n "${DB_PASSWORD:-}" && echo given || echo missing'; done; }
rotate() { app rotate id rotate sec_rotate ,watch -e SPRING_DATASOURCE_HIKARI_MAX_LIFETIME=30000 -e SPRING_DATASOURCE_HIKARI_MAXIMUM_POOL_SIZE=3 -e SPRING_DATASOURCE_HIKARI_CONNECTION_TIMEOUT=1000; till rotate 'line from the pool'; sleep 2; T0=$(date +%s); echo "## the password changes while the app runs (life of a line: 30 s instead of 30 min, 3 lines)"
  echo "alter role rot_app password '$R2';" | q; login rotate rot_app $R2; at "new password in the database and in the vault ($(date -u +%T))"; till rotate 'line from the pool: none' 180; at "no line left"; docker logs -t $S-rotate 2>&1 | grep -E 'line from the pool|FATAL' | sed -E 's/^[0-9-]+T([0-9:]+)[^ ]* .* secrets +: /\1 /; s/^[0-9-]+T([0-9:]+)[^ ]* .*(FATAL.*)/\1 \2/' | awk '{k=$0; sub(/^[^ ]+ /,"",k)} !s[k]++' | cut -c1-330; echo "the log names the reason by itself: $(docker logs $S-rotate 2>&1 | grep -v " secrets " | grep -c "password authentication failed") lines"
  T1=$(date -u +%FT%TZ); docker restart -t 5 $S-rotate >/dev/null; since rotate "$T1" 'line from the pool: works'; echo "after a restart:"; docker logs --since "$T1" $S-rotate 2>&1 | grep -oE 'new login.*' | tail -1; }
pair() { app r1 id pair sec_pair "" --ip 10.231.7.11; till r1 'Started BankApp'; app r2 id pair sec_pair "" --ip 10.231.7.12; till r2 'Started BankApp'; echo 'server { listen 80; location / { proxy_pass http://apps; proxy_connect_timeout 1s; proxy_next_upstream error timeout http_502 http_503; } } upstream apps { server 10.231.7.11:8080 max_fails=1 fail_timeout=2s; server 10.231.7.12:8080 max_fails=1 fail_timeout=2s; }' > "$K/pub/n.conf"
  docker run -d --name $S-door --network $N -m 64m -v "$K/pub/n.conf:/etc/nginx/conf.d/default.conf:ro" nginx:1.30-alpine >/dev/null; docker run -d --name $S-client --network $N -m 64m -e PASS="$PASS" --entrypoint sh nginx:1.30-alpine -c "sleep 1; while :; do curl -s -m 5 -o /dev/null -w '%{http_code}\n' -H \"Authorization: Bearer \$PASS\" http://$S-door/accounts/A1; sleep .05; done" >/dev/null
  who() { echo "select coalesce(string_agg(usename || ' ' || n, ', '), 'nobody') from (select usename, count(*) n from pg_stat_activity where datname = 'sec_pair' group by 1 order by 1) x;" | q; }; T0=$(date +%s); echo "## two users in turn, two copies of the app, requests all the time"; at "lines: $(who)"; login pair bank_b $B1; at "vault: bank_b, name and password together"
  for x in r1 r2; do T1=$(date -u +%FT%TZ); docker restart -t 10 $S-$x >/dev/null; since $x "$T1" 'Started BankApp'; at "$x is back; lines: $(who)"; done
  echo "alter role bank_a nologin;" | q; at "bank_a may not log in any more"; sleep 3; echo "answers: $(docker logs $S-client 2>&1 | sort | uniq -c | xargs)"; }
logins > "$K/o1" 2>&1 & rotate > "$K/o2" 2>&1 & pair > "$K/o3" 2>&1 & wait
{ echo "# $(date -u +%F), Spring Boot 4.2.1, Spring Cloud 2026.0.1, HashiCorp Vault 2.2.3, PostgreSQL 18.6. Azure is not tested here."; cat "$K"/o[123]; } > secrets.txt
for x in good stranger expired rotate r1; do docker logs $S-$x; done > "$K/all" 2>&1; for p in $FILE $ROOT $P1 $R1 $R2 $A1 $B1; do grep -qF $p "$K/all" secrets.txt && echo "SECRET LEAK"; done; cat secrets.txt; tail -3 "$K/openssl.log" | cut -c1-200
