#!/bin/bash
# The experiments for video 1.   bash startup.sh [build]   Result: startup.txt (no real password is ever printed; all are made up for this run)
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; W=$(pwd -W); N=bank-lab; S=$N-v1; K=$(cygpath -m "$(mktemp -d)"); mkdir "$K/pub"; GOOD=$(openssl rand -hex 12)
end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; docker exec $N-db psql -U postgres -qc "drop database if exists start_a with (force)" -c "drop database if exists start_b with (force)" -c "drop role if exists bank_app" -c "drop role if exists literal_app" >/dev/null 2>&1; docker stop $N-db >/dev/null; rm -rf "$K"; }; trap end EXIT
bash ../lab/lab.sh db
[ "${1:-}" = build ] && docker run --rm -m 1500m --cpus 3 -v "$W/startup-app:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package -DskipTests
q() { docker exec -i $N-db psql -U postgres -v ON_ERROR_STOP=1 -q; }      # bank_app: an owner of one small database, no administrator. literal_app: its password really is the text ${DB_PASSWORD}
printf '%s\n' "create role bank_app login password '$GOOD';" "create role literal_app login password '\${DB_PASSWORD}';" "create database start_a owner bank_app;" "create database start_b owner literal_app;" | q
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }; openssl genrsa -out "$K/k.pem" 2048 2>/dev/null; openssl rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub" 2>/dev/null
H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
app() { local n=$1 u=$2 d=$3; shift 3; docker run --name $S-$n --network $N -m 700m --cpus 2 -v "$W/startup-app/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_USER=$u -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/$d -e PASS_OFFICE_KEY=file:/key/office.pub "$@"; }
IMG=eclipse-temurin:21-jre; J="java -jar bank.jar"; pick() { grep -oE "$1" "$K/$2" | awk '!s[$0]++' | head -${3:-6}; }
app wrong bank_app start_a -e DB_PASSWORD=not-the-password $IMG $J > "$K/wrong" 2>&1; echo "exit $?" >> "$K/wrong" &
app missing bank_app start_a $IMG $J > "$K/missing" 2>&1 & app literal literal_app start_b -d $IMG $J >/dev/null & wait
app strict bank_app start_a -e DB_PASSWORD=$GOOD -e SPRING_PROFILES_ACTIVE=strict-value $IMG $J > "$K/strict" 2>&1 &
app debug bank_app start_a -d -e DB_PASSWORD=$GOOD $IMG $J --debug >/dev/null
printf '%s\n' '#!/usr/bin/env bash' ': "${DB_PASSWORD:?DB_PASSWORD must be set before the bank opens}"' 'exec java -jar bank.jar "$@"' > "$K/pub/start.sh"; app early bank_app start_a $IMG bash /key/start.sh > "$K/early" 2>&1; echo "exit $?" >> "$K/early"
till() { for i in $(seq 160); do docker logs $S-$1 2>&1 | grep -q "$2" && return; sleep .25; done; echo "never seen: $1 $2"; }; wait; till literal "4 application ready"; till debug "4 application ready"
docker logs $S-literal > "$K/literal" 2>&1; docker logs $S-debug > "$K/debug" 2>&1
app slow bank_app start_a -d -e DB_PASSWORD=$GOOD -e SPRING_PROFILES_ACTIVE=slow-opening $IMG $J >/dev/null; till slow "3 last job begins"
look() { for p in actuator/health/readiness actuator/health/liveness accounts/A1; do docker exec $S-slow curl -s -m 5 -w " [%{http_code}]" -H "Authorization: Bearer $PASS" localhost:8080/$p; echo "   <- /$p"; done; }
sleep 1; look > "$K/during" 2>&1; till slow "4 application ready"; look > "$K/after" 2>&1; docker logs $S-slow > "$K/slow" 2>&1
F='(FATAL: [a-zA-Z ]+"[a-z_]+"|APPLICATION FAILED TO START|Tomcat (initialized|started)[^(]*|Started BankApp|[1-4] (the web|application|last job)[a-z ]+)'
{ echo "# $(date -u +%F), Spring Boot 4.2.1, $(docker run --rm $IMG java -version 2>&1 | sed -n 2p | grep -oE 'Temurin-[0-9.+]+'), $(docker exec $N-db postgres --version | grep -oE '[0-9]+\.[0-9]+' | head -1) PostgreSQL"
  echo "## jar"; docker run --rm -v "$W/startup-app/target:/a:ro" maven:3.9.16-eclipse-temurin-21 bash -c 'cd /tmp; cp /a/bank.jar .; jar tf bank.jar | sed -E "s#^(BOOT-INF/lib/).+#\1*.jar#; s#^(BOOT-INF/classes/).+#\1...#; s#^(org/springframework/boot/loader/).*#\1...#" | sort | uniq -c | grep -E "lib/\*|classes/\.|loader/|MANIFEST"; jar xf bank.jar META-INF/MANIFEST.MF 2>/dev/null; cat META-INF/MANIFEST.MF | grep -E "Main-Class|Start-Class"'
  for r in wrong missing; do echo "## $r password"; pick "$F" $r; done; echo "same FATAL line: $([ -n "$(pick 'FATAL: .*' wrong 1)" ] && [ "$(pick 'FATAL: .*' wrong 1)" = "$(pick 'FATAL: .*' missing 1)" ] && echo yes || echo no)"; echo "placeholder named anywhere in the missing log: $(grep -c 'DB_PASSWORD' "$K/missing")"
  echo '## user whose real password is the text ${DB_PASSWORD}, variable not set'; pick "$F" literal 8
  echo "## @Value with a missing value"; pick "Could not resolve placeholder '[A-Z_]+'[^\"]{0,40}" strict 1; echo "database asked: $(grep -c 'HikariPool-1 - Start' "$K/strict")"
  echo "## checked before the start"; cat "$K/early"
  echo "## slow opening"; grep -oE "^[0-9T:.-]+Z|$F" "$K/slow" | awk '/Z$/{t=substr($0,12,12);next}{print t, $0}'; echo "during the last job:"; cat "$K/during"; echo "after it:"; cat "$K/after"
  echo "## --debug report"; grep -nE "^(Positive|Negative) matches" "$K/debug"; for c in DataSourceAutoConfiguration TomcatServletWebServerAutoConfiguration HibernateJpaAutoConfiguration; do grep -m1 -A3 -E "^   $c( matched|:)" "$K/debug"; done; sed -n '/^Negative matches/,/^Exclusions/p' "$K/debug" | grep -m3 -A3 -E "^   (Redis|Mongo|Kafka|Jms|Rabbit|H2|DataSource|UserDetails)[A-Za-z]*AutoConfiguration"; } > startup.txt 2>&1
grep -qF "$GOOD" startup.txt "$K"/wrong "$K"/missing "$K"/slow && echo "PASSWORD LEAK" ; cat startup.txt | cut -c1-230
