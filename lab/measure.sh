#!/bin/bash
# What the running app really does: results in measured.txt, about a minute.   bash measure.sh   (after: bash lab.sh jar)
# Every part has its own app and, where it stops things, its own database, so the parts can run at the same time.
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; W=$(pwd -W); N=bank-lab; P=$(cat .dbpw); K=$(cygpath -m "$(mktemp -d)"); mkdir -p "$K/out"
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
openssl genrsa -out "$K/k.pem" 2048 2>/dev/null && mkdir "$K/pub" && openssl rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub" 2>/dev/null || { echo "no key"; exit 1; }       # the containers see only the public half
H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
ready() { until docker exec "$1" pg_isready -q -h 127.0.0.1 -U postgres; do sleep .5; done; }
newdb() { docker run -d --name "$N-db-$1" --network $N -m 300m -e POSTGRES_PASSWORD="$P" -e POSTGRES_DB=bank postgres:18.6 >/dev/null; ready "$N-db-$1"; }
# app NAME DATABASE "docker options" app arguments …
app() { local n=$1 d=$2 e=$3; shift 3; docker run -d --name "$N-$n" --network $N -m 600m --cpus 2 -v "$W/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_HOST="$d" -e DB_PASSWORD="$P" -e PASS_OFFICE_KEY=file:/key/office.pub $e eclipse-temurin:21-jre java -jar bank.jar "$@" >/dev/null
  for i in $(seq 80); do docker logs "$N-$n" 2>&1 | grep -q "Started BankApp" && return; sleep .5; done; echo "NOT STARTED"; docker logs "$N-$n" 2>&1 | grep -E "Reason|Description" -A3 | head; }
lines() { docker logs "$N-$1" 2>&1 | grep -oE '\] [a-zA-Z.\[/]+[^:]*: .*' | cut -c3-170; }
web() { local n=$1; shift; docker exec "$N-$n" curl -s -m 45 -w ' [%{http_code}] %{time_total}s\n' "$@"; }
sql() { docker exec "$N-db-$1" psql -U postgres -d bank -Atc "$2"; }
# a slow transfer without any trick in the app: somebody else holds the row for 6 seconds
slow() { (sql $1 "begin; select 1 from account where id='A1' for update; select pg_sleep(6); commit" >/dev/null) & sleep 1; (web $1 -X POST -H "Authorization: Bearer $PASS" -H 'Content-Type: application/json' -d '{"from":"A1","to":"B2","amount":50}' localhost:8080/transfers > "$K/slow-$1"; echo "curl exit $?" >> "$K/slow-$1") & sleep 2; }
p1() { echo "## 1 The jar"; unzip -p target/bank.jar META-INF/MANIFEST.MF | grep -E "Main-Class|Start-Class"; echo "libraries: $(unzip -l target/bank.jar | grep -c 'BOOT-INF/lib/.*jar')"; echo "## 2 The start, in order"; app one $N-db ""; lines one; }
p3() { echo "## 3 Which setting wins (built in 8080, environment 8081, command line 8082)"; (app env $N-db "-e SERVER_PORT=8081") & (app cli $N-db "-e SERVER_PORT=8081" --server.port=8082) & wait; lines env | grep "Tomcat started"; lines cli | grep "Tomcat started"
  echo "## 4 No password given"; docker run --rm --network $N -m 600m -v "$W/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_HOST=$N-db -e PASS_OFFICE_KEY=file:/key/office.pub eclipse-temurin:21-jre java -jar bank.jar 2>&1 | grep -oE "(Caused by|FATAL|Could not resolve).{0,140}" | sort -u | head -5; }
p5() { newdb five; app five $N-db-five ""; echo "## 5 Database stopped: health and the two lamps"; for s in before stopped; do for x in health health/liveness health/readiness; do echo "$s $x $(web five localhost:8080/actuator/$x)"; done; [ $s = before ] && docker stop -t 2 $N-db-five >/dev/null; done; }
stopit() { newdb $1; app $1 $N-db-$1 ""; slow $1; docker kill -s $2 $N-$1 >/dev/null; sleep 1; [ $2 = TERM ] && echo "new customer: $(web $1 localhost:8080/actuator/health/readiness)"; sleep 6; cat "$K/slow-$1"; echo "balance of A1: $(sql $1 "select balance from account where id='A1'")"; [ $2 = TERM ] && lines $1 | grep -iE "graceful|shutdown|Closing"; wait; echo "exit code of the app: $(docker inspect -f '{{.State.ExitCode}}' $N-$1)"; }
p6() { echo "## 6 Stop signal in the middle of a transfer"; stopit six TERM; }
p7() { echo "## 7 kill -9 in the middle of a transfer"; stopit seven KILL; }
clean() { docker rm -f $N-one $N-env $N-cli $N-five $N-six $N-seven $N-db-five $N-db-six $N-db-seven >/dev/null 2>&1; }
# bash measure.sh stop 3  = the stop test 3 x 4 times, one short line each: answer code, curl exit, balance
if [ "${1:-}" = stop ]; then
  one() { stopit "s$1" TERM > "$K/r$1" 2>&1; echo "$(grep -oE '\[[0-9]{3}\] [45678]\.[0-9]' "$K/r$1") $(grep -E 'curl|balance' "$K/r$1" | tr '\n' ' ')"; docker rm -f $N-s$1 $N-db-s$1 >/dev/null; }
  for b in $(seq "$2"); do for i in 1 2 3 4; do one $b$i & done; wait; done; rm -rf "$K"; exit; fi
clean; docker start $N-db >/dev/null; ready $N-db; for p in p1 p3 p5 p6 p7; do $p > "$K/out/$p" 2>&1 & done; wait; cat "$K"/out/* > measured.txt; clean; rm -rf "$K"; echo "## done" >> measured.txt
