# Release downloads

The landing page links here as `/downloads/<product_id>_<platform>_x64.zip`,
so the filenames must match exactly:

    car_sales_system_linux_x64.zip     car_sales_system_windows_x64.zip
    agri_pos_linux_x64.zip             agri_pos_windows_x64.zip
    pharma_pos_linux_x64.zip           pharma_pos_windows_x64.zip
    supermarket_pos_linux_x64.zip      supermarket_pos_windows_x64.zip
    produce_system_linux_x64.zip       produce_system_windows_x64.zip

Linux zips are produced by `scripts/build_linux_releases.sh` into `../dist/`;
copy them here before deploying. Windows zips must be built on Windows.

The zips are deliberately gitignored — they are ~20 MB each, and five
products across two platforms is well past what belongs in the repo or in a
Vercel static deployment. Host them on object storage (Vercel Blob, R2, S3)
and point the hrefs in `app/page.tsx` at that bucket once the bundles are
real; the local `public/downloads` path is fine for testing a single product.
