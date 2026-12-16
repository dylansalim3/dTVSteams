import { test, expect } from 'vitest';
import fs from 'node:fs';

test('mobile-only and release-please merges can trigger a release', () => {
  const workflow = fs.readFileSync('.github/workflows/release.yml', 'utf8');
  const pushTrigger = workflow.split('  workflow_dispatch:')[0];
  expect(pushTrigger).not.toMatch(/^    paths:/m);
  expect(workflow).toContain('push_web_changed');
});
