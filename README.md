# SQL Server in Docker — Team-Ready Starter

This repository lets your teammates `git clone` and spin up the **same SQL Server DB** with schema + seeds using Docker.

## 1) Files & Folders
- `docker-compose.yml`: SQL Server + init runner
- `.env.example`: fill SA_PASSWORD, DB_NAME, DB_PORT → copy to `.env`
- `scripts/init-db.sh`: waits for DB then runs `init/*.sql` in filename order
- `init/01_schema.sql`: **PUT YOUR CREATE TABLE/INDEX/FK HERE**
- `init/02_procs.sql`: **PUT YOUR STORED PROCEDURES HERE**
- `init/05_seed_items.sql` (optional): base items if your seeds need them
- `init/10_seed_game_demo_v7.sql`: world/seed (copied from your file)
- `init/20_seed_scenario_seed.sql`: scenario/tuning seed (copied from your file)

## 2) One-Time Setup (Developer)
```bash
cp .env.example .env
# edit .env and set SA_PASSWORD (strong password), DB_NAME if needed
docker compose up -d
```

The `db-init` service will apply all SQL in `init/` in lexical order:
`01_schema.sql` → `02_procs.sql` → `05_seed_items.sql` → `10_*` → `20_*` …

## 3) Verify
- In Azure Data Studio: connect to `localhost,1433` as `sa` / your password
- Or via container:
```bash
docker exec -it mssql /opt/mssql-tools/bin/sqlcmd -S localhost -U sa -P "<password>" -Q "SELECT name FROM sys.databases"
```

## 4) Game Client
Point your `game_play_r8.py` to the container DB (example in README below).

### Example env-driven connection (Python)
```python
import os, pyodbc
DRIVER   = os.getenv("SQLSERVER_DRIVER", "ODBC Driver 18 for SQL Server")
HOST     = os.getenv("SQLSERVER_HOST", "localhost")
PORT     = os.getenv("SQLSERVER_PORT", "1433")
DATABASE = os.getenv("SQLSERVER_DB",   os.getenv("DB_NAME","game_demo"))
USER     = os.getenv("SQLSERVER_USER", "sa")
PASSWORD = os.getenv("SQLSERVER_PASSWORD", "YourStrong@Passw0rd!")

encrypt = "yes" if "18" in DRIVER else "no"
conn = pyodbc.connect(
    f"DRIVER={{{DRIVER}}};SERVER={HOST},{PORT};DATABASE={DATABASE};"
    f"UID={USER};PWD={PASSWORD};Encrypt={encrypt};TrustServerCertificate=yes"
)
```

## 5) Typical Team Flow
1. **You** export schema/procs into `init/01_schema.sql` and `init/02_procs.sql`.
2. Commit + push.
3. **Teammate**
   ```bash
   git clone <repo>
   cd <repo>
   cp .env.example .env && edit SA_PASSWORD
   docker compose up -d
   # DB now up with schema + seeds
   ```

## 6) Notes
- Keep `.env` **out of Git**. Use `.gitignore` (included).
- If seeds refer to item names, add them first in `05_seed_items.sql`.
- On FK **multiple cascade** issues, prefer `ON DELETE NO ACTION` and control delete order in scripts.
