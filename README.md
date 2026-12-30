# Spring Boot as a bank branch: the sample app
One small money-transfer service behind the Spring Boot videos of The Stack Underflow. Spring Boot 4.2.1, Java 21, PostgreSQL 18.6. You need Docker and bash; on Windows, use Git Bash (the scripts use its `pwd -W` and `cygpath`).

| Run | What it shows |
|---|---|
| `bash lab/lab.sh test` | All 19 tests: 200, 400, 401, 403, 404, 409, 500, and no lost money |
| `bash video1/startup.sh build` | The start: wrong and missing password give the same error, a check before the start, started is not ready |
| `bash video2/beans.sh` | Beans: with `@Service`, without it, and with `new` in a `@Bean` method; what is behind the repository interface |
| `bash video3/lost-update.sh build` | Ten transfers at once. Without a lock the balance ends at 99 (sometimes 98), with the lock at 90 |
| `bash video4/traps.sh` | `@Transactional`: which exceptions roll back, a caught exception, a method that calls itself, flush before commit, ten busy connections |
| `bash video5/secrets.sh build`, then `bash video5/secrets.sh all` | A vault with certificate login (HashiCorp Vault): right, strange and expired certificate, an open and a closed drawer; the password changes while the app runs; two users in turn |
| `bash video6/denied.sh build`, then `bash video6/denied.sh all` | 401, 403 and a strange 500: the same requests twice, only the error class differs; seven bad passes, each with one thing wrong |
| `bash video7/closing.sh build`, then `health`, `stop` or `many 10` | Health DOWN after 30 seconds while liveness and readiness say UP; a normal stop and two kills in the middle of a transfer, before and after the commit; the normal stop 40 times |
| `bash lab/lab.sh down` | Removes the database and its network |

- `lab/` is the repaired app. `video3/first-version/` is the same app with the bug: the only difference is how the service reads the two accounts.
- The lock is one way. Another is `@Version`: there the late transfer gets an error and must try again.
- For learning only. The database password is made up on your computer and stays in `lab/.dbpw`, which git ignores.
