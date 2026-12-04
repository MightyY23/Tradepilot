Infra

docker compose up --build starts Postgres, API, worker and web.

If you use the Postgres URL, add psycopg[binary]==3.2.3 to
apps/api/requirements.txt. The default SQLite path needs no extra driver.