/**
 * What a THEYE product web imports.
 *
 * Two halves. The **design** half is the glass language ported from
 * `theye_ui`, so a product's web looks like its desktop. The **plumbing** half
 * is everything behind sign-in and reading data, so thirteen webs share one
 * copy of it exactly as thirteen Flutter products share `theye_pos`.
 *
 * Nothing here opens a database. A product web reaches its company's records
 * through `access_portal`, which is the only place that holds a credential.
 */

// The design half.
export * from "./palette.ts";
export * from "./css.ts";
export * from "./components/glass.tsx";
export * from "./nav.ts";
export * from "./components/shell.tsx";
export * from "./components/product-page.tsx";
export * from "./theme.tsx";

// The plumbing half.
export * from "./portal.ts";
export * from "./session.ts";
export * from "./auth-routes.ts";
export * from "./control-routes.ts";
export * from "./components/sign-in.tsx";
export * from "./components/recovery-setup.tsx";
export * from "./components/branding-setup.tsx";
export * from "./components/record-expense.tsx";
