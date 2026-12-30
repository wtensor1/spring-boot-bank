#!/bin/bash
# The experiments for video 7.   bash closing.sh build | health | stop | many ROUNDS   Results: health.txt, stop.txt, many.txt
# Throw-away apps and databases with made-up money; the client runs in its own container, so it lives on when the app stops. Keys and passes are made for one run and never printed.
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")" || exit 1; W=$(pwd -W); N=bank-lab; S=$N-v7
if [ "${1:-}" = build ]; then mkdir -p app; cp -r ../lab/pom.xml ../lab/src app/; cp extra/Hold.java app/src/main/java/bank/
  # two test-only holds: after both UPDATEs were sent but before the commit; and after the commit but before the answer
  sed -i 's#^\( *\)to.put(slip.amount());#&\n\1accounts.flush(); Hold.at("before");#' app/src/main/java/bank/TransferService.java
  sed -i 's#{ return service.transfer(slip, user.getName()); }#{ var r = service.transfer(slip, user.getName()); Hold.at("after"); return r; }#' app/src/main/java/bank/TransferController.java; grep -c 'Hold.at' app/src/main/java/bank/Transfer{Service,Controller}.java
  docker run --rm --name $S-mvn -m 1500m --cpus 4 -v "$W/app:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package -Dmaven.test.skip=true; exit; fi
K=$(cygpath -m "$(mktemp -d)"); [ -d "$K" ] || exit 1; mkdir "$K"/{key,p,o}; PW=$(openssl rand -hex 12); end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; rm -rf "${K:?}"; }; trap end EXIT
docker network inspect $N >/dev/null 2>&1 || docker network create --subnet 10.231.7.0/28 $N >/dev/null
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }; openssl genrsa -out "$K/k.pem" 2048 2>/dev/null; openssl rsa -in "$K/k.pem" -pubout -out "$K/key/office.pub" 2>/dev/null
h=$(printf '{"alg":"RS256"}' | b64); c=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 1800)) | b64); printf '%s.%s.%s' "$h" "$c" "$(printf '%s.%s' "$h" "$c" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)" > "$K/p/maya"
printf '#!/bin/bash\n# pay APP HOLD LIMIT: one transfer of 50, its status, time and curl exit code\ncurl -s -m "$3" -o /dev/null -w "answer %%{http_code} after %%{time_total} s, " -H "Authorization: Bearer $(cat /p/maya)" -H "X-Hold: $2" -H "Content-Type: application/json" -d "{\\"from\\":\\"A1\\",\\"to\\":\\"B2\\",\\"amount\\":50}" http://$1:8080/transfers; echo "curl exit $?"\n' > "$K/p/pay.sh"
docker run -d --name $S-client --network $N -m 200m -v "$K/p:/p:ro" eclipse-temurin:21-jre sleep 3600 >/dev/null; pay() { docker exec $S-client bash /p/pay.sh "$S-$1" "$2" "${3:-60}"; }; now() { date -u +%H:%M:%S.%1N; }
db() { docker run -d --name $S-db$1 --network $N -m 300m -e POSTGRES_PASSWORD="$PW" -e POSTGRES_DB=bank postgres:18.6 >/dev/null; until docker exec $S-db$1 pg_isready -q -h 127.0.0.1 -U postgres; do sleep .5; done; }; sql() { docker exec -i $S-db$1 psql -U postgres -d bank -Atc "$2"; }
started() { local i; for i in $(seq 240); do docker logs --since "$2" $S-$1 2>&1 | grep -q 'Started BankApp' && return; sleep .25; done; echo "$1 did not start"; docker logs $S-$1 2>&1 | grep -E 'ERROR|Caused' | head -4; }
app() { local n=$1 d=$2; shift 2; docker run -d --name $S-$n --network $N -m 600m --cpus 2 -v "$W/app/target:/app:ro" -v "$K/key:/key:ro" -w /app -e DB_HOST=$S-db$d -e DB_PASSWORD="$PW" -e PASS_OFFICE_KEY=file:/key/office.pub eclipse-temurin:21-jre java -jar bank.jar "$@" >/dev/null; started $n 0; }
money() { sql $1 "select string_agg(id || ' ' || balance, ', ' order by id) from account"; }; log() { docker logs $S-$1 2>&1 | grep -E "$2" | grep -oE '^[^ ]+ +[A-Z]+|: .*' | paste -d' ' - - | cut -c12-190; }
code() { docker inspect -f '{{.State.ExitCode}}' $S-$1; }; gone() { local i; for i in $(seq 240); do [ "$(docker inspect -f '{{.State.Running}}' $S-$1)" = false ] && return; sleep .25; done; echo "still running"; }; at() { local i; for i in $(seq 100); do docker logs $S-$1 2>&1 | grep -q "HOLD $2" && return; sleep .1; done; echo "no hold"; }

# --- three pages of one app at the same moment, with four settings ---
ask() { docker exec $S-client bash -c 'for p in health health/liveness health/readiness; do (curl -s -m '"$2"' -o /tmp/'"$1"'${p//\//-} -w "%{http_code} after %{time_total} s" http://'"$S-$1"':8080/actuator/$p > /tmp/w'"$1"'${p//\//-}; echo " curl exit $?" >> /tmp/w'"$1"'${p//\//-}) & done; wait; for p in health health/liveness health/readiness; do printf "%-18s %-40s %s\n" $p "$(cat /tmp/w'"$1"'${p//\//-})" "$(cat /tmp/'"$1"'${p//\//-} 2>/dev/null | cut -c1-90)"; rm -f /tmp/'"$1"'${p//\//-}; done'; }
if [ "$1" = health ]; then db h
  app plain h & app short h --spring.datasource.hikari.connection-timeout=3000 --spring.datasource.hikari.validation-timeout=1000 & app withdb h --management.endpoint.health.group.readiness.include=readinessState,db & wait
  all() { for a in plain short withdb; do (ask $a 60 > "$K/o/$a") & done; wait; for a in plain short withdb; do echo "[$a] $1"; cat "$K/o/$a"; done; }
  { echo "# $(date -u +%F), Spring Boot 4.2.1, Java 21, PostgreSQL 18.6. plain = our settings; short = pool waits 3 s, not 30; withdb = database added to readiness"; all "database running"; docker stop -t 5 $S-dbh >/dev/null; all "database stopped"
    echo "[plain] database stopped, a caller that waits only 5 seconds"; ask plain 5; for a in plain short; do echo "[$a] what the log says"; docker logs $S-$a 2>&1 | grep -E 'ealth check failed|Connection is not available|UnknownHost' | grep -oE 'WARN.*|[A-Za-z.]*(Exception).*' | sort | uniq -c | cut -c1-260 | head -5; done
    docker start $S-dbh >/dev/null; until docker exec $S-dbh pg_isready -q -h 127.0.0.1 -U postgres; do sleep .5; done; sleep 2; all "database running again, no app restarted"; docker inspect -f '{{.Name}} restarts: {{.RestartCount}}' $S-plain $S-withdb; } > health.txt 2>&1; cat health.txt; fi

# --- stop signal and kill at chosen moments; every case has its own app and database ---
one() { local n=$1 hold=$2 sig=$3 limit=$4 args=${5:-}; db $n; app $n $n $args; echo "before: $(money $n)"; pay $n "$hold" $limit > "$K/o/pay$n" & local p=$!
  if [ "$hold" != none ]; then at $n "${hold% *}"; echo "at the hold: $(money $n) | open transactions: $(sql $n "select count(*) from pg_stat_activity where datname='bank' and state='idle in transaction'")"; fi
  if [ $sig != none ]; then echo "$(now) signal $sig"; docker kill -s $sig $S-$n >/dev/null; sleep 1; echo "a new customer, 1 s later: $(docker exec $S-client curl -s -m 5 -o /dev/null -w '%{http_code}, ' http://$S-$n:8080/actuator/health/readiness; echo "curl exit $?")"; docker logs $S-$n >/dev/null; fi
  wait $p; echo "$(now) customer: $(cat "$K/o/pay$n")"; [ $sig = none ] && [ $limit -lt 10 ] && sleep 6; [ $sig != none ] && { gone $n; echo "exit code: $(code $n)"; }; echo "after: $(money $n)"; log $n 'raceful|HOLD|Closing|HikariPool-1 - Shutdown|JPA EntityManager|Shutdown phase'; }
if [ "$1" = stop ]; then
  t() { local n=$1 what=$2; shift 2; { echo "## $what"; one $n "$@"; } > "$K/o/r$n" 2>&1; }
  t 1 "1 no stop" none none 60 & t 2 "2 stop signal, transfer needs 5 s" "before 5" TERM 60 & t 3 "3 kill BEFORE the commit" "before 20" KILL 60 & wait
  t 4 "4 kill AFTER the commit, before the answer" "after 20" KILL 60 & t 5 "5 no stop, the customer waits only 2 s of 5" "before 5" none 2 & t 6 "6 stop signal, transfer needs 12 s, the app may wait 5 s" "before 12" TERM 60 --spring.lifecycle.timeout-per-shutdown-phase=5s & wait
  { echo "# $(date -u +%F), Spring Boot 4.2.1, Java 21, PostgreSQL 18.6"; for i in 1 2 3 4 5 6; do cat "$K/o/r$i"; done; } > stop.txt; cat stop.txt; fi

# --- the normal stop, many times: does the customer always get the answer? 4 apps side by side, client outside the app's container ---
if [ "$1" = many ]; then for i in 1 2 3 4; do (db $i; app $i $i) & done; wait
  lap() { sql $1 "update account set balance = case id when 'A1' then 100 else 20 end" >/dev/null; pay $1 "before 2" > "$K/o/m$1" & local p=$! s; for k in $(seq 60); do docker logs --since "$3" $S-$1 2>&1 | grep -q HOLD && break; sleep .1; done; docker kill -s TERM $S-$1 >/dev/null; wait $p; gone $1; echo "round $2 app $1: $(cat "$K/o/m$1") | $(money $1) | exit $(code $1)"; }
  { echo "# $(date -u +%F) normal stop in the middle of a transfer"; for r in $(seq "$2"); do for i in 1 2 3 4; do (s=$(date -u +%Y-%m-%dT%H:%M:%SZ); if [ $r -gt 1 ]; then docker start $S-$i >/dev/null; started $i "$s"; fi; lap $i $r "$s") & done; wait; done; } > many.txt; cat many.txt; fi
grep -qF "$c" ./*.txt && echo "PASS LEAK"; exit 0
