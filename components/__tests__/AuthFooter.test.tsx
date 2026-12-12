import React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import AuthFooter from "@/components/AuthFooter";

describe("AuthFooter (public sign-in pages)", () => {
  const original = process.env.NEXT_PUBLIC_APP_NAME;
  afterEach(() => {
    process.env.NEXT_PUBLIC_APP_NAME = original;
  });

  it("shows the app name and no version number", () => {
    process.env.NEXT_PUBLIC_APP_NAME = "Test CRM";
    const html = renderToStaticMarkup(<AuthFooter />);

    expect(html).toContain("Test CRM");
    expect(html).not.toMatch(/\d+\.\d+/);
  });
});
