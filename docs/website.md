# Landing page

The public product website lives in `site/`, independently of the native app. It is plain HTML,
CSS, and JavaScript with local artwork, system fonts, and no runtime dependencies, analytics,
cookies, forms, remote fonts, or third-party embeds. GitHub Pages still processes visitor
requests to deliver the site; see [GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Editing and checking

```sh
node scripts/check-site.mjs
```

Serve `site/` with a local static server to preview it. Check narrow and wide screens, light and
dark appearance, keyboard focus, 200% text sizing, and reduced motion. The screenshot selector
uses ordinary buttons; without JavaScript, all three views remain available.

The images are optimized versions of the cropped screenshots in `docs/images/`. The supplied
Ottno tactical stealth mark keeps its original colors and proportions on a contrasting light
tile, including the favicon. These Ottno assets are covered by [TRADEMARKS.md](../TRADEMARKS.md);
no new third-party artwork or app dependency is introduced.

## Publishing

`.github/workflows/pages.yml` checks website pull requests without deployment permissions.
Only `main` can upload the `site/` directory and deploy it. Actions are pinned to commit SHAs;
the deploy job alone receives `pages: write` and `id-token: write`. There is no deployment
token or Cloudflare credential in the repository.

Enable GitHub Pages with **GitHub Actions** as its build source in the repository's Pages
settings. Configure the `github-pages` environment to allow deployment only from `main`.
Maintain the repository's existing reviews, required CI, and organization 2FA requirements.
Merge through a reviewed pull request; do not bypass branch protection to publish.

## Domain setup

Before routing DNS, verify `ottnolabs.com` for **Ottno-Labs**, not another organization:

1. Organization **Settings > Verified and approved domains** verifies organizational identity.
   Use the exact TXT name and value GitHub supplies.
2. Organization **Settings > Pages > Add a domain** separately verifies Pages ownership,
   protecting `ottnolabs.com` and immediate subdomains such as `terminal.ottnolabs.com` against
   takeover by another GitHub account. Keep this TXT record permanently.
3. Set the repository's Pages custom domain to `terminal.ottnolabs.com`, then create only a
   DNS-only CNAME from `terminal.ottnolabs.com` to `ottno-labs.github.io`. Do not include the
   repository name in the CNAME target, and do not create wildcard records.
4. Wait for GitHub to issue its certificate, then enable **Enforce HTTPS**. Verify the public
   page, certificate, HTTP-to-HTTPS redirect, and both domain verifications.

Identity verification does not substitute for Pages verification. The organization's current
website and contact email must also match verified domains to show the profile's Verified badge;
verifying `ottnolabs.com` alone does not verify an `ottnoai.com` contact address.

DNS and GitHub settings are external to this checkout. `site/CNAME` records the intended host,
but an Actions-based deployment requires the custom domain in the repository's Pages settings.
Do not add routing DNS before ownership and the deployment are ready. Remove the routing record
before disabling Pages or deleting the site, while keeping the Pages verification TXT record.
Leave unrelated apex, mail, and DNS records unchanged.

## Security boundaries

The page's restrictive meta CSP permits only local scripts, styles, and images, prohibits
network APIs and forms, and avoids inline code. It also sends a no-referrer policy via HTML.
Only public website assets are uploaded, not the app checkout or its build products.

GitHub Pages cannot set arbitrary response headers. A meta CSP cannot enforce `frame-ancestors`,
and this site cannot configure HTTP `X-Frame-Options`, `Permissions-Policy`, or HSTS itself.
For those additional headers, a separately approved Cloudflare proxy and hostname-scoped response
header rules would be needed. A DNS-only CNAME does not activate Cloudflare WAF or proxy protection.
Do not enable a zone-wide policy, HSTS `includeSubDomains`, or preloading without reviewing every
affected service. See [GitHub's domain verification guidance](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/verifying-your-custom-domain-for-github-pages).
