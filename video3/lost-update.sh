#!/bin/bash
# Ten transfers of 1 at once, on the first version (no lock) and the repaired one, side by side.   bash lost-update.sh [build]   Result: lost-update.txt
# held = another session holds row A1 for 3 s, so all ten surely overlap. free = nobody helps: how often does it happen by itself?
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; W=$(pwd -W); B=$(cd .. && pwd -W); N=bank-lab; K=$(cygpath -m "$(mktemp -d)"); mkdir "$K/pub"
end() { docker rm -f $N-before $N-after >/dev/null 2>&1; docker stop $N-db >/dev/null; rm -rf "$K"; }; trap end EXIT
bash ../lab/lab.sh db; P=${DBPW:-$(cat ../lab/.dbpw)}
if [ "${1:-}" = build ]; then                              # both jars at the same time, 1.5 GB each
  for d in "$W/first-version" "$B/lab"; do docker run --rm -m 1500m --cpus 3 -v "$d:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package -DskipTests & done; wait; fi
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }    # a pass for Maya, with a key that is thrown away afterwards
openssl genrsa -out "$K/k.pem" 2048 2>/dev/null; openssl rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub" 2>/dev/null
H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
sql() { docker exec $N-db psql -U postgres -d "$1" -Atc "$2"; }
run() { # run VERSION FOLDER: own database, own app
  local v=$1 db=film_$1 c=$N-$1 i m codes; sql postgres "drop database if exists $db with (force)" >/dev/null 2>&1; sql postgres "create database $db" >/dev/null
  docker rm -f $c >/dev/null 2>&1; docker run -d --name $c --network $N -m 700m --cpus 3 -v "$2/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/$db -e DB_PASSWORD="$P" -e PASS_OFFICE_KEY=file:/key/office.pub eclipse-temurin:21-jre java -jar bank.jar >/dev/null
  for i in $(seq 120); do docker logs $c 2>&1 | grep -q "Started BankApp" && break; sleep .5; done
  for m in held held held free free free free free; do
    sql $db "update account set balance = case id when 'A1' then 100 else 20 end" >/dev/null
    [ $m = held ] && { sql $db "begin; select 1 from account where id='A1' for update; select pg_sleep(3); commit" >/dev/null & sleep .5; }
    codes=$(docker exec -e T="$PASS" $c bash -c 'for i in $(seq 10); do curl -s -m 30 -o /dev/null -w "%{http_code} " -X POST -H "Content-Type: application/json" -H "Authorization: Bearer $T" -d "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":1}" localhost:8080/transfers & done; wait')
    echo "$v $m: $codes| A1 B2 = $(sql $db "select balance from account order by id" | tr '\n' ' ')"; done > "$K/$v"; docker logs $c 2>&1 | grep -oE "Hibernate ORM core version [0-9.A-Za-z]+|Starting BankApp using Java [0-9.]+" | tr '\n' ' ' >> "$K/$v"; echo >> "$K/$v"; }
run before "$W/first-version" & run after "$B/lab" & wait
{ echo "Right answer: A1 90, B2 30. $(date -u +%F)"; cat "$K/before" "$K/after"; } | tee lost-update.txt
