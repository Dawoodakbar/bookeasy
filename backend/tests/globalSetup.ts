import { migrate } from '../src/migrations.js';
import { recreateDatabase, testDatabaseUrl } from './testDatabase.js';

export default async function setup(): Promise<void> {
  await recreateDatabase('bookeasy_test');
  await migrate(testDatabaseUrl());
}
