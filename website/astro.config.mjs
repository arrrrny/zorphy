// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

// The site is built to a PATH SUBPATH of the shared zuraffa.com host, not its
// own domain. The zuraffa repo's Pages workflow builds each package's site and
// mounts it under that subpath, so one custom domain serves every package.
//
// Per-package values come from env vars so this config is fleet-reusable:
//   SITE_BASE_URL (default /zorphy/) — the subpath (Starlight `base`)
//   SITE_TITLE    (default Zorphy)
const BASE = process.env.SITE_BASE_URL || "/zorphy/";
const TITLE = process.env.SITE_TITLE || "Zorphy";

// The sync script writes the grouped wiki sidebar (derived from zread's
// wiki.json). The hand-written guides sidebar below is static. The zread wiki
// is generated output (git-ignored), so a checkout without it still builds:
// fall back to an empty wiki sidebar instead of failing the docs gate.
const wikiSidebarPath = fileURLToPath(
  new URL("./src/content/sidebar-wiki.json", import.meta.url),
);
let wikiSidebar = [];
try {
  wikiSidebar = JSON.parse(readFileSync(wikiSidebarPath, "utf8"));
} catch (e) {
  // No generated wiki sidebar in this checkout (versions/ tree absent).
  // A corrupt sidebar is NOT that case: surface it instead of silently
  // shipping the site without the wiki section.
  if (e.code !== "ENOENT") throw e;
}

export default defineConfig({
  site: "https://zuraffa.com",
  base: BASE,
  outDir: "./dist",
  // The assets live in static/ (the Docusaurus layout this site replaced);
  // Astro's default public dir is public/.
  publicDir: "./static",
  integrations: [
    starlight({
      title: TITLE,
      description:
        "Zorphy — small, readable Dart declarations turned into fully featured immutable classes, patches, unions and wire codecs.",
      disable404Route: false,
      favicon: "/img/favicon.ico",
      social: [
        {
          icon: "github",
          label: "GitHub",
          href: "https://github.com/arrrrny/zorphy",
        },
      ],
      sidebar: [
        {
          label: "Guides",
          items: [
            { label: "Getting Started", link: "/guides/intro/" },
            { label: "Features", link: "/guides/features/" },
            { label: "Zorphy vs Freezed", link: "/guides/vs-freezed/" },
            {
              label: "Migrating from Freezed",
              link: "/guides/migrating-from-freezed/",
            },
          ],
        },
        {
          label: "Guides — v3.2 to v3.11",
          items: [
            { label: "Composite Principal Keys", link: "/guides/composite-keys/" },
            { label: "Declaring Indexes", link: "/guides/entity-indexes/" },
            { label: "Redacting Sensitive Fields", link: "/guides/redacted-fields/" },
            { label: "Mock Data and Fixtures", link: "/guides/mock-data/" },
            { label: "Schema Versioning", link: "/guides/schema-versioning/" },
            { label: "The Entity Descriptor", link: "/guides/entity-descriptor/" },
            { label: "Generated Contract Tests", link: "/guides/contract-tests/" },
            { label: "The MCP Server", link: "/guides/mcp-server/" },
            { label: "The CLI", link: "/guides/cli/" },
            { label: "Collection Deltas", link: "/guides/collection-deltas/" },
            { label: "Cross-Library Inheritance", link: "/guides/cross-library-inheritance/" },
            { label: "@ZorphyDomainBool", link: "/guides/domain-bool/" },
            { label: "@ZorphyIntent", link: "/guides/intent/" },
            { label: "Plugins", link: "/guides/plugins/" },
            { label: "@ZorphyState", link: "/guides/state/" },
          ],
        },
        {
          label: "Guides — Examples",
          items: [
            { label: "Basic Entity", link: "/guides/examples/basic/" },
            { label: "Comprehensive Example", link: "/guides/examples/comprehensive/" },
            { label: "Domain Gallery", link: "/guides/examples/domain-gallery/" },
            { label: "Defaults and Converters", link: "/guides/examples/defaults-and-converters/" },
            { label: "Factories and Constructors", link: "/guides/examples/factories-and-constructors/" },
            { label: "Enums", link: "/guides/examples/enums/" },
            { label: "Generics", link: "/guides/examples/generics/" },
            { label: "JSON Serialization", link: "/guides/examples/json/" },
            { label: "Nested Objects", link: "/guides/examples/nested/" },
            { label: "Nullability and Hashing", link: "/guides/examples/nullability-and-hash/" },
            { label: "Patch Updates", link: "/guides/examples/patches/" },
            { label: "Polymorphism", link: "/guides/examples/polymorphism/" },
            { label: "Filters and Queries", link: "/guides/examples/filters-and-query/" },
            { label: "Compare Helpers", link: "/guides/examples/compare-to/" },
            { label: "Static Helpers", link: "/guides/examples/static-methods/" },
          ],
        },
        ...wikiSidebar,
      ],
    }),
  ],
});
