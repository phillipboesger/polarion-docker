import { chromium } from 'playwright';

const POLARION_URL = process.env.POLARION_URL || 'http://localhost';
const POLARION_USER = process.env.POLARION_USER || 'admin';
const POLARION_PASS = process.env.POLARION_PASS || 'admin';
const TIMEOUT_MS = 60000;

const browser = await chromium.launch({ headless: true });
const page = await browser.newPage();

try {
  await page.goto(`${POLARION_URL}/polarion/`, { waitUntil: 'domcontentloaded', timeout: TIMEOUT_MS });

  // Trial activation is expected on fresh instances.
  const trialButton = page.getByRole('button', { name: 'Start 30-Day Trial' });
  if (await trialButton.isVisible({ timeout: 5000 }).catch(() => false)) {
    await trialButton.click();
    await page.waitForLoadState('domcontentloaded');
  }

  const usernameField = page.locator('input[name="j_username"]');
  const passwordField = page.locator('input[name="j_password"]');
  const loginFormVisible = await usernameField.isVisible({ timeout: 10000 }).catch(() => false);

  if (loginFormVisible) {
    await usernameField.fill(POLARION_USER);
    await passwordField.fill(POLARION_PASS);

    const submit = page.locator('input[type="submit"], button[type="submit"], button:has-text("Log In"), button:has-text("Sign In")').first();
    if (await submit.isVisible({ timeout: 3000 }).catch(() => false)) {
      await submit.click({ timeout: 10000 });
    } else {
      await passwordField.press('Enter');
    }

    // Do not rely on hash routes: login is successful when the login form disappears.
    await page.waitForFunction(
      () => !document.querySelector('input[name="j_username"], input[name="j_password"]'),
      { timeout: TIMEOUT_MS }
    );
  }

  await page.waitForLoadState('domcontentloaded', { timeout: TIMEOUT_MS });

  const currentUrl = page.url();
  const loginStillVisible = await usernameField.isVisible({ timeout: 1000 }).catch(() => false);
  if (!loginStillVisible && currentUrl.includes('/polarion/') && !currentUrl.includes('j_security_check')) {
    await page.screenshot({ path: '/tmp/polarion-ui-smoke.png', fullPage: true });
    console.log(`UI smoke test passed - landed on: ${currentUrl}`);
  } else {
    await page.screenshot({ path: '/tmp/polarion-ui-smoke-failed.png', fullPage: true }).catch(() => {});
    throw new Error(`Login failed or incomplete - url=${currentUrl}, loginStillVisible=${loginStillVisible}`);
  }
} finally {
  await browser.close();
}
