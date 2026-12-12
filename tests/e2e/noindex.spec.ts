import { test, expect } from "@playwright/test";

// What a signed-out visitor (or a search crawler) gets.
test.use({ storageState: { cookies: [], origins: [] } });

test.describe("Search engine and version exposure", () => {
  for (const path of ["/", "/en/sign-in", "/en/crm/accounts", "/api/reports/export"]) {
    test(`${path} is sent with X-Robots-Tag: noindex`, async ({ request }) => {
      const res = await request.get(path, { maxRedirects: 0 });
      expect(res.headers()["x-robots-tag"]).toBe("noindex");
    });
  }

  test("robots.txt does not disallow crawling, so crawlers can see the noindex", async ({ request }) => {
    const body = await (await request.get("/robots.txt")).text();
    expect(body).not.toMatch(/^\s*disallow:\s*\/\s*$/im);
  });

  test("the sign-in page shows no version number", async ({ page }) => {
    await page.goto("/en/sign-in");
    const footer = page.locator("footer");
    await expect(footer).toBeVisible();
    await expect(footer).not.toContainText(/\d+\.\d+/);
  });
});
