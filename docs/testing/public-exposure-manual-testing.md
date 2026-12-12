# Public exposure: manual testing

What a signed-out visitor or a search crawler can see. Automated counterpart:
`tests/e2e/noindex.spec.ts`. Run the steps against each host after a deploy: `crm.`,
`qa.crm.` and `previews.radeengineering.com`.

| # | Step | Expected |
|---|---|---|
| 1 | `curl -sI https://<host>/` , then the same for `/en/sign-in`, `/en/crm/accounts`, `/api/reports/export` | Each response includes `x-robots-tag: noindex` |
| 2 | Open `https://<host>/robots.txt` | Nothing disallows crawling of `/` |
| 3 | Open `/en/sign-in` signed out, in a window at least 768px wide, and read the footer | App name only; no CRM or Next.js version |

After a production deploy, also use URL Inspection → *Test live URL* in Search Console on
`https://crm.radeengineering.com/en/sign-in`; it should report that indexing is blocked by `noindex`.
