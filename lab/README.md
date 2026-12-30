# Bank branch: the sample app for the Spring Boot page and videos
One small money-transfer service: Spring Boot 4.2.1, Java 21, PostgreSQL 18. Everything runs in Docker (`bash lab.sh test`), nothing is installed on the PC.

| Address | Who may | Answer |
|---|---|---|
| `POST /transfers` `{"from":"A1","to":"B2","amount":50}` | scope `transfer`, and only from your own account | 200 receipt, 400, 401, 403, 404, 409, 500 |
| `GET /accounts/{id}` | any login, only your own account | 200 view without private fields |
| `GET /report` | scope `manager`, a rule on the method | 200 or 403 |
| `/actuator/health/**` | everybody | 200 or 503 |

Layers: controller (web only) → service (rules, transaction) → repository (SQL) → entity. Slips (`TransferRequest`, `TransferReceipt`, `AccountView`) go in and out; the entity stays inside.
Profile `demo` adds what the videos need to show going wrong: an entity sent out, a complaints desk that catches everything, a bug after the first change.
