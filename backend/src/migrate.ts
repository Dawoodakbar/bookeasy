import { loadEnvFile, readDatabaseUrl } from './config.js';
import { migrate, MigrationError } from './migrations.js';
import { describeStartProblem } from './startProblem.js';

try {
  loadEnvFile();
  const applied = await migrate(readDatabaseUrl(process.env));
  console.log(applied.length ? `Applied: ${applied.join(', ')}` : 'Database is already up to date.');
} catch (err) {
  // The text of a failed migration comes from our own SQL files, and is needed to correct them.
  console.error(`Could not migrate: ${err instanceof MigrationError ? err.message : describeStartProblem(err)}`);
  process.exitCode = 1;
}
