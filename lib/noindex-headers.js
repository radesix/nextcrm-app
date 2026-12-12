// Keep the whole deployment out of search engines. This is a private CRM, and the
// same app answers on crm., qa.crm., previews. and *.vercel.app, so the rule has no
// host condition: every response from every host carries the header.
//
// Do NOT "help" by also disallowing crawling in robots.txt. A crawler that may not
// fetch a page never sees its noindex, and the URL can then stay in results. See
// docs/reference/LESSONS_LEARNED.md.
//
// CommonJS (not TS) so next.config.js can require it at config-load time.
function noindexHeaders() {
  return [
    {
      source: "/:path*",
      headers: [{ key: "X-Robots-Tag", value: "noindex" }],
    },
  ];
}

module.exports = { noindexHeaders };
