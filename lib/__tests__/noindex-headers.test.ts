// The CRM is a private tool: every host this app serves (crm., qa.crm.,
// previews., *.vercel.app) must tell search engines not to index it.
jest.mock("next-intl/plugin", () => () => (config: unknown) => config);

type HeaderRule = {
  source: string;
  has?: unknown;
  missing?: unknown;
  headers: { key: string; value: string }[];
};

const nextConfig = require("../../next.config.js") as {
  headers?: () => Promise<HeaderRule[]>;
};

describe("noindex on every response", () => {
  it("next.config.js sends X-Robots-Tag: noindex for all paths on all hosts", async () => {
    const rules = (await nextConfig.headers?.()) ?? [];
    const siteWide = rules.find((r) => r.source === "/:path*");

    expect(siteWide?.headers).toContainEqual({ key: "X-Robots-Tag", value: "noindex" });
    // A host/cookie condition would leave some hosts or visitors indexable.
    expect(siteWide?.has).toBeUndefined();
    expect(siteWide?.missing).toBeUndefined();
  });
});
