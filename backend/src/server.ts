import { createServer } from 'node:http';
import pg from 'pg';
import { createApp } from './app.js';
import { loadEnvFile, readConfig } from './config.js';

function main(): void {
  loadEnvFile();
  const config = readConfig(process.env);

  const pool = new pg.Pool({ connectionString: config.databaseUrl, connectionTimeoutMillis: 5000 });
  // Without this, losing an idle database connection would crash the server.
  pool.on('error', (err) => console.error('Database connection lost:', err.message));

  const server = createServer(createApp({ ...config, pool }));
  server.on('error', (err) => {
    console.error(`Could not start: ${err.message}`);
    process.exit(1);
  });
  server.listen(config.port, config.host, () => {
    console.log(`BookEasy API running at http://${config.host}:${config.port}/api`);
  });

  const stop = () => {
    server.close(() => void pool.end());
    server.closeIdleConnections();
  };
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
}

try {
  main();
} catch (err) {
  console.error(`Could not start: ${(err as Error).message}`);
  process.exit(1);
}
