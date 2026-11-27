// Resolve migrations que ficaram sem finished_at em _prisma_migrations.
//
// O ExecStartPre roda `prisma migrate deploy`. Se o systemd mata o processo no
// meio (timeout de start), o Prisma deixa a linha da migration sem finished_at
// e passa a recusar todo deploy futuro com P3009. No SQLite o Prisma não roda a
// migration dentro de uma transação, então as statements anteriores ao kill já
// foram commitadas.
//
// Aqui reaplicamos o migration.sql statement por statement, ignorando "duplicate
// column name" (o caso comum), e marcamos a migration como aplicada. Uso:
//
//   node recover-migrations.js <dev.db> <migrations dir>
//
// ponytail: split por ';' e só trata ALTER TABLE ADD COLUMN; se um dia houver
// migration com `;` dentro de string/trigger, trocar por um splitter real.

const { DatabaseSync } = require("node:sqlite");
const fs = require("node:fs");
const path = require("node:path");

const [, , dbPath, migrationsDir] = process.argv;
const db = new DatabaseSync(dbPath);

const failed = db
  .prepare(
    "SELECT migration_name FROM _prisma_migrations WHERE finished_at IS NULL AND rolled_back_at IS NULL",
  )
  .all();

for (const { migration_name } of failed) {
  const file = path.join(migrationsDir, migration_name, "migration.sql");
  if (!fs.existsSync(file)) {
    console.log(`excalidash-prestart: ${migration_name}: sem migration.sql, ignorando`);
    continue;
  }

  const sql = fs
    .readFileSync(file, "utf8")
    .replace(/--[^\n]*/g, "")
    .replace(/\/\*[\s\S]*?\*\//g, "");

  for (const stmt of sql.split(";")) {
    if (!stmt.trim()) continue;
    try {
      db.exec(stmt);
    } catch (err) {
      if (!/duplicate column name/i.test(err.message)) throw err;
    }
  }

  db.prepare(
    "UPDATE _prisma_migrations SET finished_at = datetime('now'), applied_steps_count = 1 WHERE migration_name = ? AND finished_at IS NULL",
  ).run(migration_name);

  console.log(`excalidash-prestart: ${migration_name}: aplicada`);
}
