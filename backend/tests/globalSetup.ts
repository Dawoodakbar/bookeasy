import { migrate } from '../src/migrations.js';
import { createWorkerDatabases } from './testDatabase.js';

export default () => createWorkerDatabases((url) => migrate(url));
