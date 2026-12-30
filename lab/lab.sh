#!/bin/bash
# Everything for the bank lab, in Docker.   bash lab.sh test | jar | db | down
set -eu; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; W=$(pwd -W); N=bank-lab; DBPW=${DBPW:-$(cat .dbpw 2>/dev/null || true)}
[ -n "$DBPW" ] || { DBPW=$(head -c 12 /dev/urandom | base64 | tr -dc a-zA-Z0-9); echo "$DBPW" > .dbpw; }           # made up for this lab, never committed
db() { docker network inspect $N >/dev/null 2>&1 || docker network create --subnet 10.231.7.0/28 $N >/dev/null; docker inspect $N-db >/dev/null 2>&1 || docker run -d --name $N-db --network $N -m 512m -e POSTGRES_PASSWORD="$DBPW" -e POSTGRES_DB=bank postgres:18.6 >/dev/null
  docker start $N-db >/dev/null; for i in $(seq 60); do docker exec $N-db pg_isready -q -h 127.0.0.1 -U postgres && return; sleep .5; done; echo "database not ready"; exit 1; }
mvn() { docker run --rm --name $N-mvn --network $N -m 2g --cpus 4 -v "$W:/app" -v $N-m2:/root/.m2 -w /app -e DB_HOST=$N-db -e DB_PASSWORD="$DBPW" maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp "$@"; }
case $1 in test) db; mvn test;; jar) mvn package -DskipTests;; db) db;; down) docker rm -f $N-db; docker network rm $N;; esac
