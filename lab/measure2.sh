#!/bin/bash
# Two results that need the computer to themselves: the start time, and the 11th caller when all ten lines are busy. About a minute.
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; W=$(pwd -W); N=bank-lab; P=$(cat .dbpw); K=$(cygpath -m "$(mktemp -d)"); mkdir "$K/pub"
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
openssl genrsa -out "$K/k.pem" 2048 2>/dev/null; openssl rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub" 2>/dev/null
H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
docker start $N-db >/dev/null; until docker exec $N-db pg_isready -q -h 127.0.0.1 -U postgres; do sleep .5; done
docker rm -f $N-ten >/dev/null 2>&1; docker run -d --name $N-ten --network $N -m 700m --cpus 4 -v "$W/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_HOST=$N-db -e DB_PASSWORD="$P" -e PASS_OFFICE_KEY=file:/key/office.pub eclipse-temurin:21-jre java -jar bank.jar >/dev/null
until docker logs $N-ten 2>&1 | grep -q "Started BankApp"; do sleep .5; done
sql() { docker exec $N-db psql -U postgres -d bank -Atc "$1"; }
sql "update account set balance=100 where id='A1'" >/dev/null
sql "begin; select 1 from account where id='A1' for update; select pg_sleep(36); commit" >/dev/null &      # somebody holds the row, so ten transfers wait with a line in hand
sleep 1; T='curl -s -m 60 -o /dev/null -w %{http_code}\n -X POST -H Content-Type:application/json -d {"from":"A1","to":"B2","amount":1} localhost:8080/transfers'
for i in $(seq 10); do docker exec $N-ten $T -H "Authorization: Bearer $PASS" > "$K/t$i" & done; sleep 3
{ echo "start alone: $(docker logs $N-ten 2>&1 | grep -oE 'Started BankApp.*')"
  echo "11th caller, only wants to read: $(docker exec $N-ten curl -s -m 60 -w ' [%{http_code}] %{time_total}s' -H "Authorization: Bearer $PASS" localhost:8080/accounts/A1)"; until [ "$(cat "$K"/t* | wc -l)" = 10 ]; do sleep .5; done   # wait does not see them from inside this pipe
  echo "the ten transfers: $(cat "$K"/t* | tr '\n' ' ')"; echo "balance A1: $(sql "select balance from account where id='A1'")"
  docker logs $N-ten 2>&1 | grep -oE "HikariPool-1 - Connection is not available.{0,120}" | head -1; } | tee measured2.txt
docker rm -f $N-ten >/dev/null; docker stop $N-db >/dev/null; rm -rf "$K"
