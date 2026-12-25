import { loadEnvFile, readDatabaseUrl } from './config.js';
import { migrate } from './migrations.js';

try {
  loadEnvFile();
  const applied = await migrate(readDatabaseUrl(process.env));
  console.log(applied.length ? `Applied: ${applied.join(', ')}` : 'Database is already up to date.');
} catch (err) {
  console.error((err as Error).message);
  process.exitCode = 1;
}
