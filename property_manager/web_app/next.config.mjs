/** @type {import('next').NextConfig} */
export default {
  // web_core ships TypeScript sources rather than a build step, exactly as the
  // Flutter products consume theye_ui and theye_pos as source packages.
  transpilePackages: ["@theye/web-core"],
};
